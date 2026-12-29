-- nvim --headless -u NONE -i NONE -l tests/run.lua
local api = vim.api
local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)
vim.cmd.runtime("plugin/harneov.lua")
local plugin = require("harneov")
local win = require("harneov.window")
local render = require("harneov.render")
local function wait(f)
  assert(vim.wait(4000, f, 10), "timeout: " .. vim.fn.execute("messages"))
end
local function contents(s)
  return table.concat(api.nvim_buf_get_lines(s.view.buf, 0, -1, false), "\n")
end

local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp .. "/nested", "p")
vim.fn.writefile({}, tmp .. "/a b.png")
vim.uv.fs_symlink(tmp .. "/a b.png", tmp .. "/nested/sym.png")
assert(render.resolve(tmp, "<a%20b.png>") == tmp .. "/a b.png")
assert(render.resolve(tmp, tmp .. "/a b.png"))
assert(not render.resolve(tmp .. "/nested", "../a b.png"))
assert(not render.resolve(tmp .. "/nested", "sym.png"))
assert(not render.resolve(tmp, "https://example.org/foo.png"))
assert(not render.resolve(tmp, "data:image/png;base64,a"))
assert(not render.resolve(tmp, "missing.png"))

local cmd = { "python3", root .. "/tests/server.py" }
plugin.setup({ cmd = cmd, math = false, images = false })
local start = api.nvim_get_current_buf()
vim.bo[start].bufhidden = "hide"
api.nvim_buf_set_lines(start, 0, -1, false, { "unsaved text" })
vim.wo.number = true
vim.o.relativenumber = true
vim.cmd.lcd(vim.fn.fnameescape(tmp))
vim.cmd("Harneov float")
local s = plugin.open()
local view = s.view
local buf = view.buf
assert(s.cwd == tmp)
assert(vim.bo[buf].buflisted and not vim.bo[buf].modifiable)
assert(api.nvim_win_get_config(view.win).relative == "editor")
vim.cmd("HarneovAsk first")
wait(function()
  return contents(s):find("π draft", 1, true)
end)
api.nvim_win_set_cursor(view.win, { 1, 0 })
wait(function()
  return not s.busy
end)
assert(api.nvim_win_get_cursor(view.win)[1] == 1)
assert(contents(s):find("π final 1 first", 1, true))
assert(not contents(s):find("draft") and not contents(s):find("WRONG"))
for _, layout in ipairs({ "split", "vsplit", "buffer", "float", "buffer" }) do
  vim.cmd("Harneov " .. layout)
  assert(api.nvim_get_current_buf() == buf)
  assert(s == plugin.open() and view.layout == layout)
  assert(vim.wo.number and vim.wo.relativenumber)
  assert(#api.nvim_list_wins() == (layout == "buffer" and 1 or 2))
  api.nvim_exec_autocmds("VimResized", {})
end
vim.cmd("normal q")
assert(api.nvim_get_current_buf() == start)
assert(vim.wo.number and vim.bo.modified and vim.api.nvim_get_current_line() == "unsaved text")
vim.cmd("Harneov buffer")
api.nvim_win_set_cursor(view.win, { api.nvim_buf_line_count(buf), 0 })
vim.cmd("HarneovAsk")
local draft = view.draft
assert(api.nvim_get_current_buf() == draft)
api.nvim_buf_set_lines(draft, 0, -1, false, { "two", "lines" })
vim.cmd("normal q")
vim.cmd("HarneovAsk")
assert(api.nvim_buf_line_count(draft) == 2)
vim.fn.maparg("<CR>", "n", false, true).callback()
wait(function()
  return not s.busy
end)
assert(contents(s):find("π final 2 two\nlines", 1, true))
assert(api.nvim_win_get_cursor(view.win)[1] == api.nvim_buf_line_count(buf))
assert(api.nvim_get_current_buf() == buf)

local confirm = vim.fn.confirm
vim.fn.confirm = function(prompt, _, default)
  assert(prompt:find("echo example", 1, true) and default == 1)
  return 1
end
plugin.ask("approval")
wait(function()
  return not s.busy
end)
vim.fn.confirm = confirm
assert(contents(s):find("Decision: decline"))
plugin.ask("wait")
plugin.stop()
wait(function()
  return not s.busy
end)
assert(view.state == "Stopped")
plugin.ask("error")
wait(function()
  return not s.busy
end)
assert(contents(s):find("Test rejection"))
plugin.ask("hidden")
win.hide(view)
wait(function()
  return not s.busy
end)
assert(contents(s):find("hidden"))
vim.cmd.lcd(vim.fn.fnameescape(tmp .. "/nested"))
local other = plugin.open("vsplit")
wait(function()
  return other.thread
end)
assert(other.thread ~= s.thread and other.cwd == tmp .. "/nested")
api.nvim_buf_delete(other.view.buf, { force = true })
assert(other.client.closed)
vim.cmd.lcd(vim.fn.fnameescape(tmp))
assert(plugin.open("buffer") == s)
plugin.ask("crash")
wait(function()
  return s.client.closed
end)
assert(contents(s):find("exited %(7%)"))
local fresh = plugin.reset()
wait(function()
  return fresh.thread
end)
assert(fresh.thread ~= s.thread and not api.nvim_buf_is_valid(buf))
assert(not api.nvim_buf_is_valid(draft))
local transcript = fresh.view
local function prompt_color(row)
  for _, mark in ipairs(vim.inspect_pos(transcript.buf, row, 0).extmarks) do
    if mark.ns == "harneov" then
      return mark.hl_group
    end
  end
end
local messages = {
  { label = "You", text = "First line\nSecond line" },
  { label = "Codex", text = "Plain reply" },
}
transcript:restore({})
for _, message in ipairs(messages) do
  transcript:message(message.label, message.text)
end
local function check_colors()
  assert(prompt_color(4) == "Identifier" and prompt_color(5) == "Identifier")
  assert(not prompt_color(8))
end
check_colors()
transcript:restore(messages)
check_colors()
api.nvim_buf_delete(fresh.view.buf, { force = true })
assert(fresh.client.closed)
vim.fn.delete(tmp, "rf")
print("harneov: offline integration tests passed")
