local M = {}

function M.check()
  local health = vim.health
  health.start("Harneov")
  if vim.fn.has("nvim-0.11") == 1 then
    health.ok("Neovim supports graphical conceal")
  else
    health.error("Install Neovim 0.11 or newer")
  end
  if vim.fn.executable("codex") == 1 then
    health.ok(vim.fn.exepath("codex"))
  else
    health.error("codex is not on PATH. Install the CLI or configure cmd.")
  end
  for _, lang in ipairs({ "markdown", "markdown_inline", "latex" }) do
    local ok, loaded = pcall(vim.treesitter.language.add, lang)
    if ok and loaded then
      health.ok(lang .. " parser")
    else
      health.warn("Missing parser: " .. lang .. ". Try :TSInstall " .. lang)
    end
  end
  local has_md, markdown = pcall(require, "render-markdown.state")
  if has_md and vim.tbl_contains(markdown.file_types or {}, "harneov") then
    health.ok("render-markdown.nvim configured for Harneov")
  else
    health.info("Using basic Markdown. Load the bundled lazy.lua preset for rich rendering.")
  end
  local ok, math = pcall(require, "math-conceal")
  if ok and math.opts.image.enabled then
    health.ok("math-conceal images enabled")
    local renderers = require("math-conceal.image").config.renderers
    local spec = renderers.harneov or math.opts.image.renderers.harneov or renderers.markdown or {}
    if not spec.backslash_math then
      health.warn("Backslash math is disabled. Use the included lazy.lua spec.")
    end
    if vim.fn.executable(spec.service_binary or "typst-concealer-service") == 0 then
      health.warn("Equation service missing. Run :checkhealth math-conceal")
    end
  else
    health.warn("math-conceal.nvim missing or graphical rendering disabled")
  end
  local found, snacks = pcall(require, "snacks")
  if found and snacks.image.config.enabled then
    health.ok("Snacks Image enabled")
  else
    health.warn("Enable snacks.image for inline plots")
  end
  if require("harneov.markdown").available() then
    health.ok("Local Mermaid renderer installed")
  else
    health.info("Optional diagrams need Node and npm ci --ignore-scripts in the plugin checkout.")
  end
  if vim.env.SSH_CONNECTION then
    health.info("SSH detected. Equations need a math-conceal transport that sends PNG bytes directly.")
  end
end

return M
