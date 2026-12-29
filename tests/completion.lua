-- Exercise real Insert-mode popup behavior in an embedded Neovim.
local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/scripts", "p")
vim.fn.mkdir(root .. "/node_modules", "p")
for _, path in ipairs({ "note.typ", "my plot.png", "LICENSE", "scripts/evolution.jl" }) do
  vim.fn.writefile({}, root .. "/" .. path)
end
vim.fn.writefile({ "note.typ" }, root .. "/.ignore")
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "-u", "NONE", "-i", "NONE" }, { rpc = true })
local function request(method, ...)
  return vim.rpcrequest(child, "nvim_" .. method, ...)
end
request("ui_attach", 90, 25, { rgb = true })
request("exec_lua", [[
  local cwd, root = ...
  vim.opt.rtp:prepend(cwd)
  require("codex_native.window").compose({
    cwd = root,
    attachments = {},
    view = { buf = vim.api.nvim_get_current_buf(), status = function() end },
  })
  local layer = vim.api.nvim_win_get_config(0).zindex
  assert(layer > 55 and layer < 65, "composer must sit between chat and Noice popupmenu")
]], { vim.fn.getcwd(), root })

local function type_and_check(keys, line, popup)
  request("input", keys)
  assert(vim.wait(1500, function()
    return request("get_current_line") == line and request("eval", "pumvisible()") == popup
  end, 10), keys .. " got " .. request("get_current_line") .. " " .. request("eval", "execute('messages')"))
end

type_and_check("Read @", "Read @", 1)
type_and_check("no", "Read @no", 1)
type_and_check("<Tab>", "Read @note.typ", 0)
type_and_check(" and no", "Read @note.typ and no", 0)
type_and_check("<Tab>", "Read @note.typ and note.typ", 1)
type_and_check("<Tab>", "Read @note.typ and note.typ", 0)
type_and_check("<CR>@sc", "@sc", 1)
type_and_check("<Tab>", "@scripts/", 1)
type_and_check("<Tab>", "@scripts/evolution.jl", 0)
type_and_check("<CR>@my", "@my", 1)
type_and_check("<Tab>", '@"my plot.png"', 0)
type_and_check("<CR>@LIC", "@LIC", 1)
type_and_check("<Tab>", '@"LICENSE"', 0)
type_and_check("<CR>user@no", "user@no", 0)
type_and_check("<CR>@../", "@../", 0)
if vim.fn.executable("rg") == 1 then
  type_and_check("<CR>@evo", "@evo", 1)
  type_and_check("<Tab>", "@scripts/evolution.jl", 0)
end
type_and_check("<CR>@no", "@no", 1)
type_and_check("<Esc>", "@no", 0)
type_and_check("<CR>@no", "@no", 1)
type_and_check("<C-n>", "@note.typ", 1)
type_and_check("<Tab>", "@note.typ", 0)
vim.fn.jobstop(child)
vim.fn.delete(root, "rf")
print("codex_native: composer path completion passed")
