-- Offline integration with the installed Lazy plugins, no Codex process.
local api = vim.api
local root = vim.fn.getcwd()
vim.o.loadplugins = true
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/lazy.nvim")
require("lazy").setup({
  spec = { { "xing-phys/harneov.nvim", dir = root } },
  pkg = { cache = vim.fn.tempname() },
  lockfile = vim.fn.tempname(),
  install = { missing = false },
  checker = { enabled = false },
  change_detection = { enabled = false },
})
assert(vim.fn.exists(":Harneov") == 2 and vim.fn.exists(":HarneovSessions") == 2)
assert(vim.fn.exists(":HarneovPick") == 2 and vim.fn.exists(":HarneovHome") == 2)
require("lazy").load({ plugins = { "harneov.nvim" } })
assert(vim.fn.maparg("<leader>ac", "n"):find("HarneovHome"))
local md = require("render-markdown")
local state = require("render-markdown.state")
assert(vim.tbl_isempty(state.validate()), vim.inspect(state.validate()))
local render = require("harneov.render")
local project = vim.fn.tempname()
vim.fn.mkdir(project, "p")
vim.fn.writefile({}, project .. "/test-plot.png")
local view = require("harneov.view").new(project, { images = true, math = true })
local buf = view.buf
require("harneov.window").show(view, "split")
render.attach(view)
assert(md.get(buf) and not state.get(buf).latex.enabled)
assert(view.math and vim.b[buf].snacks_image_attached)
assert(vim.treesitter.get_parser(buf):lang() == "markdown")
local function marks(name)
  return api.nvim_buf_get_extmarks(buf, api.nvim_create_namespace(name), 0, -1, {})
end

-- No terminal graphics required. Count explicit placements, including after restore.
local previews = 0
Snacks.image.supports = function()
  return true
end
Snacks.image.placement.new = function(target, path)
  assert(target == buf and path == vim.uv.fs_realpath(project .. "/test-plot.png"))
  previews = previews + 1
  return { close = function() previews = previews - 1 end }
end

vim.cmd("wincmd p")
assert(not md.get(api.nvim_get_current_buf()))
local text = [[## Damping

- **Envelope** $x(t)$

| Term | Meaning |
| --- | --- |
| A | Amplitude |

![Curve](test-plot.png)

```julia
f(t) = exp(-t)
```]]
-- Let the initial BufLeave debounce expire before the first background delta.
vim.wait(state.get(buf).debounce + 50)
view:delta("a", "## Damping")
assert(vim.wait(1500, function()
  return #marks("render-markdown.nvim") > 0
end))
view:complete("a", text)
local function check()
  assert(vim.wait(1500, function()
    return #marks("render-markdown.nvim") > 10
  end))
  assert(#marks("harneov.markdown") == 0, "duplicate table padding")
  assert(previews == 1)
  assert(table.concat(api.nvim_buf_get_lines(buf, 4, -2, false), "\n") == text)
  local expected = vim.fn.has("nvim-0.13") == 1 and vim.fn.has("nvim-0.13.1") == 0 and 1 or 2
  local wo = vim.wo[view.win]
  assert(wo.wrap and wo.conceallevel == expected and wo.concealcursor == "nc", wo.conceallevel)
end
check()
view:restore({ { label = "Codex", text = text } })
check()
-- Returning to the chat must not let either renderer undo its window settings.
api.nvim_set_current_win(view.win)
vim.wait(state.get(buf).debounce + 50)
check()
render.detach(view)
assert(previews == 0)
vim.fn.delete(project, "rf")
print("harneov: rich Markdown integration passed")
