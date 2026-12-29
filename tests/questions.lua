local api = vim.api
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
vim.cmd.runtime("plugin/harneov.lua")
local plugin = require("harneov")
plugin.setup({ cmd = { "python3", root .. "/tests/server.py" }, math = false, images = false })
local source = api.nvim_get_current_win()
local s = plugin.open("vsplit")
local function wait(check)
  assert(vim.wait(4000, check, 10), vim.fn.execute("messages"))
end
local function keys(text)
  api.nvim_feedkeys(vim.keycode(text), "xt", false)
end
local function pending()
  return s.questions and s.questions.panel and s.questions.panel.valid()
end
local function idle()
  return not s.busy
end
wait(function()
  return s.thread
end)
assert(s:send("ask color"))
wait(pending)
local panel = s.questions.panel
assert(api.nvim_win_get_config(panel.win).relative == "editor")
assert(s.busy and s.view.winbar:find("Question pending"))
wait(function()
  return s.plan[1] and s.plan[1].step == "Continued while pending"
end)
keys("<Esc>")
assert(not panel.valid() and s.busy and s.questions)
keys("a")
assert(pending())
keys("j<CR>")
wait(idle)
assert(s.last_answer == "Steered: Which color? Blue")
assert(not s.questions and not s.view.winbar:find("pending"))

-- Other and free text share a nonblocking input. Partial answers stay local.
assert(s:send("ask several"))
wait(pending)
keys("G<CR>")
assert(vim.bo.modifiable)
keys("iTeal<CR>")
assert(s.busy and #s.questions.answers == 1)
keys("<Esc>")
vim.cmd("HarneovAnswer")
assert(vim.bo.modifiable)
api.nvim_buf_set_lines(0, 0, -1, false, { "Less glare" })
keys("<CR>")
wait(idle)
assert(s.last_answer == "Steered: Which color? Teal\nWhy? Less glare")

-- Background chats notify without stealing focus. A completed turn can
-- receive a literal follow-up without sending queued attachments.
api.nvim_set_current_win(source)
assert(s:send("ask then finish"))
wait(idle)
assert(s.questions and not pending() and api.nvim_get_current_win() == source)
api.nvim_set_current_win(s.view.win)
local queued = { { label = "private" } }
s.attachments = queued
vim.cmd("HarneovAsk /answer")
assert(pending())
keys("G<CR>")
api.nvim_buf_set_lines(0, 0, -1, false, { "@missing.txt" })
keys("<CR>")
wait(idle)
assert(s.last_answer:find("Which color? @missing.txt", 1, true))
assert(s.attachments == queued and not s.questions)
s.attachments = {}

assert(s:send("ask color"))
wait(pending)
panel = s.questions.panel
s:interrupt()
wait(idle)
assert(not s.questions and not panel.valid())

-- A turn can also finish while the user has the picker open.
assert(s:send("ask then finish"))
wait(idle)
panel = s.questions.panel
assert(api.nvim_win_get_config(panel.win).title[1][1]:find("Follow-up", 1, true))
api.nvim_buf_delete(s.view.buf, { force = true })
assert(not s.questions and not panel.valid())
print("Harneov async questions passed")
