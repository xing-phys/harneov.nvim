-- Run after npm ci --ignore-scripts and installing the Markdown parsers.
local api = vim.api
vim.opt.rtp:prepend(vim.fn.getcwd())
local View = require("codex_native.view")
local markdown = require("codex_native.markdown")
local editor = require("codex_native.editor")
local view = View.new(vim.fn.getcwd(), { images = true, math = false })
api.nvim_set_current_buf(view.buf)
local text = [=[| A | B |
| --- | --- |
| Wording | π |

```mermaid
flowchart LR
  A[Question] --> B[Answer]
```

See [the guide](README.md:3) and [^1].

[^1]: A reference.]=]
local rows = vim.split(text, "\n")
view:replace(0, -1, rows)
local received
assert(markdown.available(), "Install the diagram dependencies with npm ci --ignore-scripts")
markdown.decorate(view, 0, #rows, text, function(_, file)
  local f = assert(io.open(file, "rb"))
  received = f:read(8)
  f:close()
end)
assert(vim.wait(8500, function()
  return received
end))
assert(received == "\137PNG\r\n\26\n")
local ns = api.nvim_create_namespace("codex_native.markdown")
assert(#api.nvim_buf_get_extmarks(view.buf, ns, 0, -1, {}) > 4)
assert(table.concat(api.nvim_buf_get_lines(view.buf, 0, -1, false), "\n") == text)
local s = { view = view, cwd = view.cwd }
api.nvim_win_set_cursor(0, { 6, 0 })
editor.yank_code(s)
assert(vim.fn.getreg('"'):find("Question"))
api.nvim_win_set_cursor(0, { 10, 33 })
editor.link(s, false)
assert(api.nvim_win_get_cursor(0)[1] == 12)
api.nvim_win_set_cursor(0, { 10, 6 })
editor.link(s, false)
assert(vim.fn.expand("%:t") == "README.md" and api.nvim_win_get_cursor(0)[1] == 3)
local file = view.diagrams.files[1]
markdown.clear(view)
assert(vim.fn.filereadable(file) == 0)
print("codex_native: Markdown, diagrams and file navigation passed")
