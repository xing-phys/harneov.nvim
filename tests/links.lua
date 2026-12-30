-- nvim --headless -u NONE -i NONE -l tests/links.lua
local api = vim.api
local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)
local plugin = require("harneov")
plugin.setup({ cmd = { "python3", root .. "/tests/server.py" }, images = false, math = false })
local session = plugin.open("buffer")
local url = "https://example.org/wiki/A_(B)?x=1&y=2#ref"
session.view:replace(0, -1, { "See [paper](" .. url .. ") and [other](https://example.net).", "http://example.org/A_(B)." })
local opened, message
vim.ui.open = function(dest)
  opened = dest
  return nil, "opener failed"
end
vim.notify = function(msg)
  message = msg
end
vim.env.SSH_CONNECTION, vim.env.SSH_TTY, vim.env.TMUX = nil, nil, nil
api.nvim_win_set_cursor(0, { 1, 6 })
vim.cmd("normal gx")
assert(opened == url and message == "opener failed")
opened, message = nil, nil

-- Intercept the clipboard calls so tests never modify a real terminal.
local osc52 = require("vim.ui.clipboard.osc52")
local copied
osc52.copy = function(reg)
  assert(reg == "+")
  return function(lines)
    copied = table.concat(lines, "\n")
  end
end
vim.env.SSH_TTY = "/dev/pts/1"
vim.cmd("normal gf")
assert(message:find("gx to copy") and not copied)
vim.cmd("normal gx")
assert(copied == url and vim.fn.getreg('"') == url and not opened)

vim.env.SSH_TTY, vim.env.SSH_CONNECTION, vim.env.TMUX = nil, "test", "test"
local executable = vim.fn.executable
vim.fn.executable = function(name)
  return name == "tmux" and 1 or executable(name)
end
local code = 0
vim.system = function(cmd, opts, done)
  assert(vim.deep_equal(cmd, { "tmux", "load-buffer", "-w", "-" }))
  assert(opts.stdin == "http://example.org/A_(B)")
  done({ code = code, stderr = "unsupported flag\n" })
end
api.nvim_win_set_cursor(0, { 2, 4 })
message = nil
vim.cmd("normal gx")
assert(vim.wait(1000, function() return message ~= nil end))
assert(message:find("terminal clipboard") and copied == url and not opened)
code, message = 1, nil
vim.cmd("normal gx")
assert(vim.wait(1000, function() return message ~= nil end))
assert(message:find("unsupported flag") and vim.fn.getreg('"') == "http://example.org/A_(B)")
print("harneov: local links and SSH clipboard passed")
