-- Load this file with dofile from a LazyVim plugin spec. The checkout can be renamed.
local dir = vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p"))
local commands =
  { "Codex", "CodexAsk", "CodexRevise", "CodexApply", "CodexDismiss", "CodexReset", "CodexAdd" }
for name in pairs(dofile(dir .. "/lua/codex_native/catalog.lua")) do
  table.insert(commands, "Codex" .. name)
end
return {
  {
    dir = dir,
    name = "codex-native.nvim",
    main = "codex_native",
    cmd = commands,
    keys = {
      { "<leader>ac", "<cmd>Codex<CR>", desc = "Open Codex" },
      { "<leader>am", "<cmd>CodexMenu<CR>", desc = "Codex actions" },
      { "<leader>as", ":CodexSide<CR>", mode = "x", silent = true, desc = "Quote in new side chat" },
      { "<leader>aS", ":CodexSides<CR>", mode = "x", silent = true, desc = "Quote in existing side chat" },
      { "<leader>aq", ":CodexAsk<CR>", mode = "x", silent = true, desc = "Ask Codex about selection" },
    },
    opts = { layout = "vsplit" },
    dependencies = { "math-conceal.nvim", "snacks.nvim" },
  },
  {
    "pxwg/math-conceal.nvim",
    main = "math-conceal",
    lazy = false,
    version = "0.2.4",
    build = false, -- use the installed typst-concealer-service
    opts = function(_, opts)
      opts.image = opts.image or {}
      opts.image.enabled = true
      local renderers = opts.image.renderers or {}
      opts.image.renderers = renderers
      -- A separate logical source keeps backslash scanning local to chat.
      renderers.codex_math = vim.tbl_extend("force", renderers.markdown or {}, {
        source_kind = "markdown",
        scanner = "markdown",
        wrapper = "mitex",
        filetypes = {},
        backslash_math = true,
      })
    end,
  },
  { "folke/snacks.nvim", opts = { image = { enabled = true } } },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "markdown", "markdown_inline", "latex" } },
  },
}
