-- Offline regression for wrapped chat layouts, including a detached TUI.
local api = vim.api
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local window = require("harneov.window")
local render = require("harneov.render")
local view = require("harneov.view").new(vim.fn.getcwd(), { math = false, images = false })
local buf = view.buf
local source = api.nvim_get_current_buf()
local original = vim.wo.conceallevel
window.show(view, "buffer")
render.attach(view)
assert(vim.wo.wrap and vim.wo.conceallevel == window.conceallevel)
if vim.version().minor == 13 and vim.version().patch == 0 then
  assert(vim.wo.conceallevel == 1, "unsafe wrapped chat layout on Neovim 0.13.0")
end

local ns = api.nvim_create_namespace("harneov.test.layout")
local line = ("**word** "):rep(20)
view.queue = { { text = "follow-up" } }
view:delta("answer", line)
view:flush()
local expected = line
for i = 1, 40 do
  local tail = api.nvim_buf_line_count(buf) - 2
  -- An inline renderer can reserve space below the current paragraph.
  local mark = api.nvim_buf_set_extmark(buf, ns, tail, 0, {
    virt_lines = { { { "preview", "Comment" } } },
  })
  vim.cmd.redraw()
  local chunk = " continued\n" .. line
  expected = expected .. chunk
  view:delta("answer", chunk)
  view:flush()
  local h = api.nvim_win_text_height(0, { start_row = tail + 1, end_row = tail + 1 })
  assert(h.all > 0)
  api.nvim_buf_del_extmark(buf, ns, mark)
  if i == 20 then
    window.hide(view)
    assert(api.nvim_get_current_buf() == source and vim.wo.conceallevel == original)
    window.show(view, "buffer")
  end
end
view:delta("answer", " done")
assert(vim.wait(2000, function()
  return api.nvim_buf_get_lines(buf, -3, -2, true)[1] == line .. " done"
end, 10))
view:complete("answer", expected .. " done")
assert(table.concat(api.nvim_buf_get_lines(buf, 4, -2, true), "\n") == expected .. " done")
assert(api.nvim_win_get_cursor(0)[1] == api.nvim_buf_line_count(buf))
render.detach(view)
window.hide(view)
assert(vim.wo.conceallevel == original)
print("harneov: wrapped streaming layout passed")
