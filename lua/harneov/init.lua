local api = vim.api
local workspace = require("harneov.workspace")
local window = require("harneov.window")
local render = require("harneov.render")
local View = require("harneov.view")
local Session = require("harneov.session")
local Passage = require("harneov.passage")
local commands = require("harneov.commands")
local activity = require("harneov.activity")
local editor = require("harneov.editor")
local context = require("harneov.context")

local M = {}
local defaults = { cmd = { "codex", "app-server" }, layout = "vsplit", math = true, images = true }
local opts = defaults
local sessions = {} -- transcript buffer -> session
local visit = 0
local group = api.nvim_create_augroup("Harneov", { clear = true })

function M.setup(config)
  opts = vim.tbl_extend("force", defaults, config or {})
end

local function cwd()
  return vim.b.harneov_cwd or workspace.editor(opts)
end

local function current()
  local direct = sessions[vim.b.harneov_buffer or api.nvim_get_current_buf()]
  if direct then
    return direct
  end
  local root, recent = cwd()
  for _, s in pairs(sessions) do
    if s.cwd == root and s.visited and (not recent or s.visited > recent.visited) then
      recent = s
    end
  end
  return recent
end
M.current = current

function M.find(root, id)
  for _, s in pairs(sessions) do
    if
      s.cwd == root
      and s.client
      and not s.client.closed
      and (s.thread == id or s.resuming == id or s.loading_id == id)
    then
      return s
    end
  end
end

function M.live(root, owner)
  local result = {}
  for _, s in pairs(sessions) do
    if s.cwd == root and s.owner == owner and s.thread and not s.client.closed then
      table.insert(result, s)
    end
  end
  table.sort(result, function(a, b)
    return (a.visited or 0) > (b.visited or 0)
  end)
  return result
end

local function dispose(session)
  local view = session.view
  require("harneov.questions").clear(session)
  sessions[view.buf] = nil
  if session.client then
    session.client:close()
  end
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

local function create(root, source)
  local view = View.new(root, opts)
  local session = Session.new(root, opts, view)
  session.source = source
  sessions[view.buf] = session
  api.nvim_create_autocmd({ "BufEnter", "WinEnter" }, {
    group = group,
    buffer = view.buf,
    callback = function()
      visit = visit + 1
      session.visited = visit
      local win = api.nvim_get_current_win()
      -- Opening a float can briefly enter the old buffer in the new window.
      local visible = view.win
        and api.nvim_win_is_valid(view.win)
        and api.nvim_win_get_buf(view.win) == view.buf
      if not visible and api.nvim_win_get_buf(win) == view.buf then
        view.win, view.previous, view.layout = win, nil, "buffer"
      end
    end,
  })
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    buffer = view.buf,
    callback = function()
      if api.nvim_get_current_buf() == view.buf then
        window.configure(view, api.nvim_get_current_win())
      end
    end,
  })
  api.nvim_create_autocmd("BufWinLeave", {
    group = group,
    buffer = view.buf,
    callback = function()
      window.remember(view, view.win)
    end,
  })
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
    a = "answer",
    Q = "queue",
    f = "fork",
    b = "branches",
    S = "sides",
    gS = "side",
    gP = "parent",
    ["@"] = "attach",
  }) do
    map(key, function()
      commands.run(session, action)
    end, "Codex " .. action)
  end
  map("gH", function()
    M.home()
  end, "Harneov home")
  map("i", compose, "Ask Codex")
  map("gF", function()
    commands.run(session, "fork", "here")
  end, "Branch through this reply")
  vim.keymap.set("x", "S", ":HarneovSides<CR>", {
    buffer = view.buf,
    silent = true,
    desc = "Quote in existing side chat",
  })
  vim.keymap.set("x", "gS", ":HarneovSide<CR>", {
    buffer = view.buf,
    silent = true,
    desc = "Ask about selection in a side chat",
  })
  vim.keymap.set("x", "gF", ":HarneovFork<CR>", {
    buffer = view.buf,
    silent = true,
    desc = "Branch through selected reply",
  })
  vim.keymap.set("x", "<CR>", ":HarneovAsk<CR>", {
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
  end, "Open link or copy URL over SSH")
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

local function open(root, layout, fresh, inherited_source)
  local source = vim.bo.buftype == "" and api.nvim_get_current_buf() or nil
  local s = not fresh and current()
  if s then
    s.source = source or s.source
    window.show(s.view, layout)
    return s
  end
  s = create(root, source or inherited_source)
  window.show(s.view, layout)
  render.attach(s.view)
  s:start(nil, {}, function() end)
  return s
end

-- Preserve every other conversation, including drafts and active streams.
-- A new subscription stays hidden until all of its history is available.
function M.navigate(from, target, spec)
  spec = spec or {}
  local root = from and from.cwd or spec.cwd or cwd()
  local origin = api.nvim_get_current_buf()
  local source = from and from.source or spec.source or (vim.bo.buftype == "" and origin or nil)
  if from then
    from.picker = nil
  end
  local existing = target and not spec.fork and M.find(root, target.id)
  if existing then
    if existing.resuming or existing.loading_id then
      return
    end
    if not from then
      existing.source = source or existing.source
      window.show(existing.view, "buffer")
    elseif existing ~= from then
      window.visit(existing.view, from.view, spec.beside)
    end
    if spec.quote and context.quote(existing, spec.quote) then
      window.compose(existing)
    end
    return existing
  end

  -- The picker status can be stale. Let thread/resume check the writer lock.
  local s = create(root, source)
  local view = s.view
  if target then
    s.resuming = not spec.fork and target.id or nil
    vim.bo[view.buf].buflisted = false
  else
    window.visit(view, from.view)
    render.attach(view)
  end
  s:start(target, spec, function(err)
    if err then
      api.nvim_buf_delete(view.buf, { force = true })
      if target and not spec.fork and err:find("already has an active writer", 1, true) then
        return vim.notify(
          target.id:sub(-6) .. " is open in another app. Close it there to continue here.",
          vim.log.levels.WARN
        )
      end
      return vim.notify("Cannot open Codex conversation: " .. err, vim.log.levels.ERROR)
    end
    if not target then
      return
    end
    s.resuming = nil
    vim.bo[view.buf].buflisted = true
    if spec.fork then
      s.auto_title = true
      s:set_name((spec.side and "Side chat" or "Branch") .. " · " .. from.name)
      s.policy, s.mode = from.policy, from.mode
      s.model, s.effort = from.model, from.effort
      s.override_model, s.override_effort = from.override_model, from.override_effort
      s:update_bar()
    end
    if not from then
      if api.nvim_get_current_buf() == origin then
        window.show(view, "buffer")
      end
      render.attach(view)
      return
    end
    local focus = (vim.b.harneov_buffer or api.nvim_get_current_buf()) == from.view.buf
      and not from.client.closed
    if focus then
      window.visit(view, from.view, spec.side or spec.beside)
    end
    render.attach(view)
    if spec.quote and not context.quote(s, spec.quote) then
      return
    end
    if spec.prompt and spec.prompt:find("%S") then
      s:send(spec.prompt)
    elseif (spec.side or spec.quote) and focus then
      window.compose(s)
    end
  end)
  return s
end

function M.home(directory)
  local home = require("harneov.home")
  local session = sessions[api.nvim_get_current_buf()]
  if not directory and session and home.return_to(session.view.previous) then
    return
  end
  if not directory and home.refresh() then
    return
  end
  local project = cwd()
  local source = vim.bo.buftype == "" and api.nvim_get_current_buf() or nil
  local root = directory and workspace.path(vim.fn.fnamemodify(directory, ":p")) or project
  if not directory and workspace.path(vim.fn.getcwd()) == workspace.root(opts) then
    root = workspace.root(opts)
  end
  if vim.fn.isdirectory(root) == 0 then
    return require("harneov.ui").warn("Missing directory " .. root)
  end
  return home.show(root, directory ~= nil or root == workspace.root(opts), opts, function(path, thread)
    local src = path == project and source and api.nvim_buf_is_valid(source) and source or nil
    if thread then
      return M.navigate(nil, thread, { cwd = path, source = src })
    end
    return open(path, "buffer", true, src)
  end)
end

local listing
function M.pick()
  if listing then
    listing:close()
  end
  local root, origin = cwd(), api.nvim_get_current_buf()
  local client
  local function valid()
    return listing == client
  end
  client = require("harneov.controls").launch(opts.cmd, root, valid, function(target)
    if cwd() ~= root or api.nvim_get_current_buf() ~= origin then
      return
    end
    if target then
      return M.navigate(nil, target)
    end
    return M.new(nil, "buffer")
  end)
  listing = client
end

function M.open(layout)
  return open(cwd(), layout)
end

function M.toggle()
  local s = current()
  if s and window.visible(s.view) then
    window.hide(s.view)
    return
  end
  return M.open()
end

function M.toggle_float()
  local s = current()
  if s and s.view.layout == "float" then
    return M.open(s.view.last_split or (opts.layout == "split" and "split" or "vsplit"))
  end
  return M.open("float")
end

function M.new(from, layout)
  if layout == "" then
    layout = nil
  end
  if layout and not vim.tbl_contains({ "split", "vsplit", "float", "buffer" }, layout) then
    return vim.notify("Use /new with split, vsplit, float or buffer.", vim.log.levels.WARN)
  end
  if from and not layout then
    return M.navigate(from)
  end
  return open(from and from.cwd or cwd(), layout, true, from and from.source)
end

function M.control(action, arg)
  local root = cwd()
  local existing = current()
  if action == "new" and not existing then
    return M.new(nil, arg)
  end
  local session = open(root)
  return commands.run(session, action, arg)
end

function M.route_selection(action, first, last, arg)
  local session = current()
  if not session or not session.thread or session.client.closed or session.switching or session.cli then
    return vim.notify("Open a Codex conversation first.", vim.log.levels.WARN)
  end
  local chat = api.nvim_get_current_buf() == session.view.buf
  if not chat and action == "fork" then
    return vim.notify("Select a reply in a Codex conversation.", vim.log.levels.WARN)
  end
  local quote = Passage.capture(first, last, session.view)
  if not quote then
    return
  end
  if not chat then
    window.show(session.view)
  end
  if action == "sides" then
    return require("harneov.controls").open(session, action, quote)
  end
  commands.from_reply(session, action, quote, arg)
end

function M.selection(first, last)
  local root = cwd()
  local session = current()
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
  local session = current()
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
      return warn("Wait for the current reply or use :HarneovStop.")
    end
    if view and view.passage and view.passage.proposal then
      return warn("Apply or discard the pending revision before selecting another passage.")
    end
    if vim.bo.buftype ~= "" then
      return warn("Use :HarneovAsk to quote a reply. :HarneovRevise needs a file buffer.")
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
    return warn("Select a passage first with v or V and :HarneovRevise.")
  else
    session = open(root)
  end
  if prompt and prompt:find("%S") then
    return commands.submit(session, prompt, revise)
  end
  window.compose(session, revise)
end

function M.apply()
  local session = current()
  local view = session and session.view
  local passage = view and view.passage
  if not passage or not passage.proposal then
    return warn("No pending revision.")
  end
  if session.busy then
    return warn("Wait for the current reply or use :HarneovStop.")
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
  local session = current()
  local view = session and session.view
  if not view or not view.passage then
    return warn("No passage attached.")
  end
  if session.busy then
    return warn("Wait for the current reply or use :HarneovStop.")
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
  local session = current()
  if session then
    session:interrupt()
  end
end

function M.reset()
  local root = cwd()
  local session = current()
  local layout
  if session then
    if session.cli then
      return warn("Exit the Codex CLI first.")
    end
    layout = session.view.layout
    window.hide(session.view)
    api.nvim_buf_delete(session.view.buf, { force = true })
  end
  return open(root, layout, true)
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
