-- From this checkout: nvim -n -i NONE -u tests/demo.lua
-- Exercise the actual lazy.nvim spec using installed dependencies and a fake peer.
local root = vim.fn.getcwd()
local specs = dofile(root .. "/lazy.lua")
specs[1].dir = root
specs[1].opts.cmd = { "python3", root .. "/tests/server.py" }
specs[1].opts.layout = "buffer"
if vim.env.SSH_CONNECTION and vim.env.TERM == "xterm-ghostty" and not vim.env.SNACKS_GHOSTTY then
  vim.env.SNACKS_GHOSTTY = "1"
end

vim.opt.runtimepath:prepend(vim.fn.stdpath("data") .. "/lazy/lazy.nvim")
vim.opt.termguicolors = true
require("lazy").setup({
  spec = specs,
  pkg = { enabled = false },
  lockfile = vim.fn.tempname(),
  install = { missing = false },
  checker = { enabled = false },
  change_detection = { enabled = false },
})
vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = vim.schedule_wrap(function()
    vim.cmd("HarneovAsk Show a damped oscillator and a definite integral.")
  end),
})
