-- lazy.nvim caches this package spec. Resolve the catalog from the installed
-- plugin directory when registering the lazy command handlers.
local function commands(plugin)
  local names = {
    "Harneov", "HarneovHome", "HarneovPick", "HarneovAsk", "HarneovRevise", "HarneovApply", "HarneovDismiss", "HarneovReset", "HarneovAdd",
  }
  for name in pairs(dofile(plugin.dir .. "/lua/harneov/catalog.lua")) do
    table.insert(names, "Harneov" .. name)
  end
  return names
end

return {
  {
    "xing-phys/harneov.nvim",
    main = "harneov",
    cmd = commands,
    keys = {
      { "<leader>ac", "<cmd>HarneovHome<CR>", desc = "Harneov home" },
      { "<leader>at", function() require("harneov").toggle() end, desc = "Show or hide chat" },
      { "<leader>af", function() require("harneov").toggle_float() end, desc = "Switch float / split" },
      { "<leader>av", "<cmd>Harneov vsplit<CR>", desc = "Chat on the right" },
      { "<leader>ah", "<cmd>Harneov split<CR>", desc = "Chat below" },
      { "<leader>ab", "<cmd>Harneov buffer<CR>", desc = "Chat in current window" },
      { "<leader>aq", "<cmd>HarneovAsk<CR>", desc = "Ask Codex" },
      { "<leader>an", "<cmd>HarneovNew<CR>", desc = "New chat" },
      { "<leader>as", "<cmd>HarneovSessions<CR>", desc = "Resume chat" },
      { "<leader>ad", "<cmd>HarneovDiff<CR>", desc = "Inspect changes" },
      { "<leader>ap", "<cmd>HarneovPermissions<CR>", desc = "Permissions" },
      { "<leader>am", "<cmd>HarneovMenu<CR>", desc = "Codex actions" },
      { "<leader>as", ":HarneovSide<CR>", mode = "x", silent = true, desc = "Quote in new side chat" },
      { "<leader>aS", ":HarneovSides<CR>", mode = "x", silent = true, desc = "Quote in existing side chat" },
      { "<leader>aq", ":HarneovAsk<CR>", mode = "x", silent = true, desc = "Ask Codex about selection" },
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
    build = vim.fn.executable("typst-concealer-service") == 0
      and "cargo build --release --manifest-path service/Cargo.toml" or false,
    opts = function(_, opts)
      opts.image = opts.image or {}
      opts.image.enabled = true
      local renderers = opts.image.renderers or {}
      opts.image.renderers = renderers
      -- A separate logical source keeps backslash scanning local to chat.
      renderers.harneov = vim.tbl_extend("force", renderers.markdown or {}, {
        source_kind = "markdown",
        scanner = "markdown",
        wrapper = "mitex",
        filetypes = {},
        backslash_math = true,
      })
    end,
  },
  { "folke/snacks.nvim", opts = { image = { enabled = true, math = { enabled = false } } } },
  {
    "MeanderingProgrammer/render-markdown.nvim",
    ft = { "markdown", "harneov" },
    opts = function(_, opts)
      -- The transcript is Markdown, but the composer and tool windows are plain text.
      vim.treesitter.language.register("markdown", "harneov")
      opts.file_types = opts.file_types or { "markdown" }
      if not vim.tbl_contains(opts.file_types, "harneov") then
        table.insert(opts.file_types, "harneov")
      end
      opts.overrides = opts.overrides or {}
      local ft = opts.overrides.filetype or {}
      opts.overrides.filetype = ft
      ft.markdown = vim.tbl_deep_extend("keep", ft.markdown or {}, { latex = { enabled = false } })
      -- Match harneov.window without loading Harneov for ordinary Markdown.
      local v = vim.version()
      local level = v.major == 0 and v.minor == 13 and v.patch == 0 and 1 or 2
      ft.harneov = vim.tbl_deep_extend("force", ft.harneov or {}, {
        render_modes = true,
        anti_conceal = { enabled = false },
        sign = { enabled = false },
        latex = { enabled = false },
        win_options = {
          conceallevel = { default = level, rendered = level },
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
        if vim.bo[ctx.buf].filetype == "harneov" then
          vim.b[ctx.buf].harneov_render_markdown = true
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
