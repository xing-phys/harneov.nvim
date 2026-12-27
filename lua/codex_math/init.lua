local api = vim.api
local window = require("codex_math.window")
local render = require("codex_math.render")
local View = require("codex_math.view")
local Session = require("codex_math.session")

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
  view.current = nil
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
  local session = sessions[root]
  if session then
    window.show(session.view, layout)
    return session
  end
  local view = View.new(root, opts)
  window.show(view, layout)
  render.attach(view)
  session = Session.new(root, opts, view)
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
  map("i", compose, "Ask Codex")
  map("<CR>", compose, "Ask Codex")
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

function M.ask(prompt)
  local session = M.open()
  if prompt and prompt:find("%S") then
    return session:send(prompt)
  end
  window.compose(session)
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
