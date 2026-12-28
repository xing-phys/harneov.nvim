local api = vim.api
local window = require("codex_native.window")
local render = require("codex_native.render")
local View = require("codex_native.view")
local Session = require("codex_native.session")
local Passage = require("codex_native.passage")
local commands = require("codex_native.commands")
local activity = require("codex_native.activity")
local editor = require("codex_native.editor")
local context = require("codex_native.context")

local M = {}
local defaults = { cmd = { "codex", "app-server" }, layout = "vsplit", math = true, images = true }
local opts = defaults
local sessions = {}
local group = api.nvim_create_augroup("CodexMath", { clear = true })

function M.setup(config)
  opts = vim.tbl_extend("force", defaults, config or {})
end

local function cwd()
  return vim.b.codex_cwd or vim.fn.getcwd()
end

local function dispose(session)
  local view = session.view
  sessions[session.cwd] = nil
  session.client:close()
  if session.panel then
    session.panel.close()
  end
  view.current = nil
  if view.passage then
    view.passage:clear()
  end
  render.detach(view)
  if view.draft and api.nvim_buf_is_valid(view.draft) then
    vim.schedule(function()
      if api.nvim_buf_is_valid(view.draft) then
        api.nvim_buf_delete(view.draft, { force = true })
      end
    end)
  end
end

local function open(root, layout)
  local src = vim.bo.buftype == "" and api.nvim_get_current_buf() or nil
  local session = sessions[root]
  if session then
    session.source = src or session.source
    window.show(session.view, layout)
    return session
  end
  local view = View.new(root, opts)
  window.show(view, layout)
  render.attach(view)
  session = Session.new(root, opts, view)
  session.source = src
  sessions[root] = session
  api.nvim_create_autocmd("BufUnload", {
    group = group,
    buffer = view.buf,
    once = true,
    callback = function()
      dispose(session)
    end,
  })
  local function map(key, fn, desc)
    vim.keymap.set("n", key, fn, { buffer = view.buf, desc = desc })
  end
  local function compose()
    window.compose(session)
  end
  for key, action in pairs({
    m = "model",
    e = "effort",
    s = "sessions",
    n = "new",
    ["?"] = "menu",
    t = "tools",
    d = "diff",
    p = "steps",
    f = "fork",
    b = "branches",
    ["@"] = "attach",
  }) do
    map(key, function()
      commands.run(session, action)
    end, "Codex " .. action)
  end
  map("i", compose, "Ask Codex")
  vim.keymap.set("x", "<CR>", ":CodexAsk<CR>", {
    buffer = view.buf,
    silent = true,
    desc = "Ask Codex about selection",
  })
  map("<CR>", function()
    local rec = view.tools[api.nvim_win_get_cursor(0)[1]]
    if rec then
      activity.detail(session, rec)
    else
      compose()
    end
  end, "Inspect activity or ask")
  map("gf", function()
    editor.link(session, false)
  end, "Open file or footnote")
  map("gx", function()
    editor.link(session, true)
  end, "Open link")
  map("<2-LeftMouse>", function()
    local rec = view.tools[api.nvim_win_get_cursor(0)[1]]
    if rec then
      activity.detail(session, rec)
    else
      editor.link(session, true)
    end
  end, "Follow link or inspect activity")
  map("yc", function()
    editor.yank_code(session)
  end, "Copy fenced code")
  map("<C-c>", function()
    session:interrupt()
  end, "Stop Codex turn")
  map("q", function()
    if view.win ~= api.nvim_get_current_win() then
      view.win, view.previous, view.layout = api.nvim_get_current_win(), nil, "buffer"
    end
    window.hide(view)
  end, "Hide Codex")
  return session
end

function M.open(layout)
  return open(cwd(), layout)
end

function M.control(action, arg)
  local root = cwd()
  local existing = sessions[root]
  local session = open(root)
  if action == "new" and not existing then
    return
  end
  return commands.run(session, action, arg)
end

function M.selection(first, last)
  local root = cwd()
  local session = sessions[root]
  local item = Passage.capture(first, last, session and session.view)
  if not item then
    return
  end
  session = open(root)
  if context.quote(session, item) then
    return session
  end
end

local function warn(message)
  vim.notify(message, vim.log.levels.WARN)
end

local function detach(view)
  view.passage:clear()
  view.passage = nil
  view.draft_revise = false
  view:status(view.state)
end

function M.ask(prompt, revise, first, last)
  local root = cwd()
  local session = sessions[root]
  local view = session and session.view
  if session and (session.switching or session.cli) then
    return warn("Wait for the conversation to load.")
  end
  if first and not revise then
    session = M.selection(first, last)
    if not session then
      return
    end
  elseif first then
    if session and session.busy then
      return warn("Wait for the current reply or use :CodexStop.")
    end
    if view and view.passage and view.passage.proposal then
      return warn("Apply or discard the pending revision before selecting another passage.")
    end
    if vim.bo.buftype ~= "" then
      return warn("Use :CodexAsk to quote a reply. :CodexRevise needs a file buffer.")
    end
    local passage = Passage.capture(first, last)
    if not passage then
      return
    end
    passage:track()
    session = open(root)
    view = session.view
    if view.passage then
      detach(view)
    end
    view.passage = passage
    view:message("Selection · " .. passage.label, passage.text)
    view:status(view.state)
    view:latest()
  elseif revise and not (view and view.passage) then
    return warn("Select a passage first with v or V and :CodexRevise.")
  else
    session = open(root)
  end
  if prompt and prompt:find("%S") then
    return commands.submit(session, prompt, revise)
  end
  window.compose(session, revise)
end

function M.apply()
  local session = sessions[cwd()]
  local view = session and session.view
  local passage = view and view.passage
  if not passage or not passage.proposal then
    return warn("No pending revision.")
  end
  if session.busy then
    return warn("Wait for the current reply or use :CodexStop.")
  end
  if passage:apply() then
    detach(view)
    view:message("Applied", "Updated " .. passage.label .. " in the buffer. Use u there to undo.")
    if view.layout == "float" or view.layout == "buffer" then
      window.hide(view)
    end
    local win = vim.fn.bufwinid(passage.buf)
    if win ~= -1 then
      api.nvim_set_current_win(win)
    end
  end
end

function M.dismiss()
  local session = sessions[cwd()]
  local view = session and session.view
  if not view or not view.passage then
    return warn("No passage attached.")
  end
  if session.busy then
    return warn("Wait for the current reply or use :CodexStop.")
  end
  if view.passage.proposal then
    view.passage.proposal = nil
    view:message("Discarded", "The original passage is still attached.")
    view:status(view.state)
  else
    detach(view)
    view:message("Detached", "Future prompts will no longer include the passage.")
  end
end

function M.stop()
  local session = sessions[cwd()]
  if session then
    session:interrupt()
  end
end

function M.reset()
  local root = cwd()
  local session = sessions[root]
  local layout
  if session then
    if session.cli then
      return warn("Exit the Codex CLI first.")
    end
    layout = session.view.layout
    window.hide(session.view)
    api.nvim_buf_delete(session.view.buf, { force = true })
  end
  return open(root, layout)
end

api.nvim_create_autocmd("VimResized", {
  group = group,
  callback = function()
    for _, session in pairs(sessions) do
      window.resize(session.view)
    end
  end,
})
api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  callback = function()
    for _, session in pairs(sessions) do
      session.client:close()
    end
  end,
})

return M
