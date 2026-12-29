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
      { "<leader>at", function() require("codex_native").toggle() end, desc = "Show or hide chat" },
      { "<leader>af", function() require("codex_native").toggle_float() end, desc = "Switch float / split" },
      { "<leader>av", "<cmd>Codex vsplit<CR>", desc = "Chat on the right" },
      { "<leader>ah", "<cmd>Codex split<CR>", desc = "Chat below" },
      { "<leader>ab", "<cmd>Codex buffer<CR>", desc = "Chat in current window" },
      { "<leader>aq", "<cmd>CodexAsk<CR>", desc = "Ask Codex" },
      { "<leader>an", "<cmd>CodexNew<CR>", desc = "New chat" },
      { "<leader>as", "<cmd>CodexSessions<CR>", desc = "Resume chat" },
      { "<leader>ad", "<cmd>CodexDiff<CR>", desc = "Inspect changes" },
      { "<leader>ap", "<cmd>CodexPermissions<CR>", desc = "Permissions" },
      { "<leader>am", "<cmd>CodexMenu<CR>", desc = "Codex actions" },
      { "<leader>as", ":CodexSide<CR>", mode = "x", silent = true, desc = "Quote in new side chat" },
      { "<leader>aS", ":CodexSides<CR>", mode = "x", silent = true, desc = "Quote in existing side chat" },
      { "<leader>aq", ":CodexAsk<CR>", mode = "x", silent = true, desc = "Ask Codex about selection" },
    },
    opts = { layout = "vsplit" },
    dependencies = { "math-conceal.nvim", "snacks.nvim", "render-markdown.nvim" },
  },
  {
    "folke/which-key.nvim",
    optional = true,
    opts_extend = { "spec" },
    opts = {
      spec = {
        { "<leader>a", group = "AI agents", mode = { "n", "x" }, icon = { icon = "󰚩", color = "cyan" } },
        { "<leader>ac", icon = { icon = "❯_", color = "green" } },
      },
    },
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
    "MeanderingProgrammer/render-markdown.nvim",
    ft = { "markdown", "codex_math" },
    opts = function(_, opts)
      -- The transcript is Markdown, but the composer and tool windows are plain text.
      vim.treesitter.language.register("markdown", "codex_math")
      opts.file_types = opts.file_types or { "markdown" }
      if not vim.tbl_contains(opts.file_types, "codex_math") then
        table.insert(opts.file_types, "codex_math")
      end
      opts.overrides = opts.overrides or {}
      local ft = opts.overrides.filetype or {}
      opts.overrides.filetype = ft
      ft.markdown = vim.tbl_deep_extend("keep", ft.markdown or {}, { latex = { enabled = false } })
      ft.codex_math = vim.tbl_deep_extend("force", ft.codex_math or {}, {
        render_modes = true,
        anti_conceal = { enabled = false },
        sign = { enabled = false },
        latex = { enabled = false },
        win_options = {
          conceallevel = { default = 2, rendered = 2 },
          concealcursor = { default = "nc", rendered = "nc" },
        },
        heading = {
          position = "inline",
          icons = { "▎ ", "│ ", "· ", "· ", "· ", "· " },
          backgrounds = { "CursorLine", "CursorLine", "Normal" },
          foregrounds = { "Title", "Function", "Identifier" },
        },
        code = {
          disable = { "mermaid" },
          language_icon = false,
          language_pad = 1,
          left_pad = 1,
          border = "hide",
          highlight = "CursorLine",
          highlight_border = "CursorLine",
          language_border = " ",
          highlight_inline = "ColorColumn",
        },
        bullet = { icons = { "•", "◦", "–" }, highlight = "Special" },
        quote = { icon = "│", highlight = { "Comment" }, repeat_linebreak = true },
        checkbox = { unchecked = { icon = "☐ " }, checked = { icon = "✓ " } },
        link = { hyperlink = "↗ ", image = "", image_custom = false, footnote = { icon = "" } },
        pipe_table = { border_virtual = true, head = "Title", row = "Normal" },
      })
      opts.on = opts.on or {}
      local attach = opts.on.attach
      opts.on.attach = function(ctx)
        if vim.bo[ctx.buf].filetype == "codex_math" then
          vim.b[ctx.buf].codex_render_markdown = true
        end
        if attach then
          attach(ctx)
        end
      end
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "markdown", "markdown_inline", "latex" } },
  },
}
