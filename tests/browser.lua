-- nvim --headless -u NONE -i NONE -l tests/browser.lua
local api = vim.api
local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)
local home = vim.fn.tempname()
vim.fn.mkdir(home, "p", 448)
vim.env.HOME = home
vim.env.SSH_CONNECTION, vim.env.SSH_TTY = nil, nil
vim.env.DISPLAY, vim.env.WAYLAND_DISPLAY = nil, nil
local plugin = require("harneov")
plugin.setup({ cmd = { "python3", root .. "/tests/server.py" }, images = false, math = false })
local s = plugin.open("buffer")
local url = "https://example.org/wiki/A_(B)?x=1&y=2#ref"
s.view:replace(0, -1, { "See [paper](" .. url .. ") and [other](https://example.net).", "http://example.org/A_(B)." })
local opened, warning
vim.ui.open = function(dest)
  opened = dest
  return nil, "opener failed"
end
vim.notify = function(msg)
  warning = msg
end
api.nvim_win_set_cursor(0, { 1, 6 })
vim.cmd("normal gx")
assert(opened == url and warning == "opener failed")
opened, warning = nil, nil
vim.env.SSH_CONNECTION = "test"
vim.cmd("normal gx")
assert(not opened and warning:find("harneov-browser", 1, true))
local socket = home .. "/.cache/harneov/browser.sock"
local script = root .. "/scripts/browser.py"
local output
local function start()
  output = ""
  local bridge = vim.system({ "python3", script }, { stdin = true, text = true, stdout = function(err, data)
    assert(not err)
    output = output .. (data or "")
  end })
  assert(vim.wait(3000, function() return vim.uv.fs_stat(socket) ~= nil end))
  return bridge
end
local function stop(bridge)
  bridge:write(nil)
  local result = bridge:wait(3000)
  assert(result.code == 0 and not vim.uv.fs_stat(socket), result.stderr)
  return output
end
local bridge = start()
local duplicate = vim.system({ "python3", script }, { stdin = true }):wait(2000)
assert(duplicate.code ~= 0 and duplicate.stderr:find("already running"))
for _, invalid in ipairs({ "file:///tmp/example", url .. "\n" .. url, "https://x " }) do
  assert(vim.system({ "python3", script, "send" }, { stdin = invalid }):wait(2000).code ~= 0)
end
local function follow()
  warning = nil
  vim.cmd("normal gx")
  assert(vim.wait(3000, function() return output:find("\n") ~= nil end))
end
vim.cmd("normal gf")
assert(warning:find("Press gx"))
follow()
assert(stop(bridge) == url .. "\n")
-- Reattach after the original SSH environment has disappeared.
vim.env.SSH_CONNECTION = nil
bridge = start()
api.nvim_win_set_cursor(0, { 2, 4 })
follow()
assert(stop(bridge) == "http://example.org/A_(B)\n")
assert(not opened and not warning)
vim.fn.delete(home, "rf")
print("harneov: browser bridge passed")
