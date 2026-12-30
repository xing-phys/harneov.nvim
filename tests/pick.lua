-- nvim --headless -u NONE -i NONE -l tests/pick.lua
local api = vim.api
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/harneov.lua")
local codex = require("harneov")
codex.setup({
  cmd = { "python3", vim.fn.getcwd() .. "/tests/server.py" },
  layout = "vsplit",
  math = false,
  images = false,
})
local origin, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
local function pick(match)
  local done
  vim.ui.select = function(items, opts, callback)
    assert(opts.format_item(items[1]):find("New session"))
    done = true
    if not match then
      return callback(nil)
    end
    for _, item in ipairs(items) do
      if opts.format_item(item):find(match, 1, true) then
        return callback(item)
      end
    end
    error("Missing " .. match)
  end
  vim.cmd("HarneovPick")
  assert(vim.wait(4000, function()
    local s = codex.current()
    return done and (not match or (s and s.thread and s.view.buf == api.nvim_get_current_buf()))
  end, 10), vim.fn.execute("messages"))
  assert(#api.nvim_list_wins() == 1 and api.nvim_get_current_win() == win)
  return codex.current()
end
assert(not pick() and api.nvim_get_current_buf() == origin)
local old = pick("Early notes")
assert(old.thread == "old" and old.source == origin)
vim.cmd("normal q")
assert(api.nvim_get_current_buf() == origin)
assert(pick("Early notes") == old)
vim.cmd("normal q")
assert(pick("New session") ~= old)
