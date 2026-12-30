local markdown = require("harneov.markdown")
local M = {}
local ts = vim.treesitter

function M.attach(view)
  local buf = view.buf
  if not pcall(ts.start, buf, "markdown") then
    vim.bo[buf].syntax = "markdown"
  end
  if not view.opts.math then
    return
  end
  local ok, result = pcall(function()
    local math = require("math-conceal")
    local runtime = require("math-conceal.nvim")
    local renderers = math.opts.image.renderers
    -- Unicode conceal parses LaTeX queries. Image rendering uses Markdown
    -- and can still work while the optional LaTeX parser is being installed.
    local ok_latex, latex = pcall(ts.language.add, "latex")
    return runtime.attach(buf, {
      owner = "harneov",
      mode = "presentation",
      source = {
        kind = "markdown",
        filetype = "markdown",
        cwd = view.cwd,
        path = vim.fs.joinpath(view.cwd, "harneov.md"),
        renderer = renderers.harneov and "harneov" or "markdown",
      },
      surfaces = { unicode = ok_latex and latex == true, image = true },
    })
  end)
  if ok then
    view.math = result
    if require("harneov.window").conceallevel == 1 then
      -- Keep the math renderers attached, but let Harneov own the chat's
      -- window options. Otherwise math-conceal restores level 2 on WinEnter.
      local options = package.loaded["math-conceal.window-options"]
      if options and options.detach then
        options.detach(buf, "render")
        options.detach(buf, "image")
      end
    end
  else
    vim.notify("Codex math preview unavailable: " .. tostring(result), vim.log.levels.WARN)
  end
end

-- Do not follow URLs, symlinks leaving the project, or links to executable
-- document formats. Keep the source visible when a preview is unavailable.
local formats = { png = true, jpg = true, jpeg = true, webp = true, gif = true }
function M.resolve(cwd, src)
  src = vim.uri_decode(src:gsub("^<(.*)>$", "%1"))
  if src:find("%c") or src:match("^%a[%w+.-]*:") then
    return
  end
  local path = vim.uv.fs_realpath(src:sub(1, 1) == "/" and src or vim.fs.joinpath(cwd, src))
  local root = vim.uv.fs_realpath(cwd)
  if not path or not root or not vim.startswith(path, root:gsub("/$", "") .. "/") then
    return
  end
  local stat = vim.uv.fs_stat(path)
  if stat and stat.type == "file" and formats[path:lower():match("%.([%w]+)$")] then
    return path
  end
end

local function place(view, path, row, col, stop, end_col)
  local snacks = require("snacks")
  if snacks.image.supports(path) then
    local placement = snacks.image.placement.new(view.buf, path, {
      type = "image",
      inline = true,
      conceal = false,
      auto_resize = true,
      max_height = 24,
      max_width = 100,
      pos = { row + 1, col },
      range = { row + 1, col, stop + 1, end_col },
    })
    table.insert(view.images, placement)
  end
end

local query
local function images(view, first, last)
  local parser = ts.get_parser(view.buf, "markdown")
  query = query or ts.query.parse("markdown_inline", "(image (link_destination) @src) @image")
  parser:parse({ first, last })
  parser:for_each_tree(function(tree, lang)
    if lang:lang() ~= "markdown_inline" then
      return
    end
    for _, match in query:iter_matches(tree:root(), view.buf, first, last, { all = true }) do
      local nodes = {}
      for id, list in pairs(match) do
        nodes[query.captures[id]] = list[1]
      end
      local row, col, stop, end_col = nodes.image:range()
      if row >= first and stop < last then
        local path = M.resolve(view.cwd, ts.get_node_text(nodes.src, view.buf))
        if path then
          place(view, path, row, col, stop, end_col)
        end
      end
    end
  end)
end

function M.images(view, first, last, text)
  local decorated, reason = pcall(markdown.decorate, view, first, last, text, place)
  if not decorated then
    vim.notify("Codex Markdown: " .. tostring(reason), vim.log.levels.WARN)
  end
  if not view.opts.images or not text:find("![", 1, true) then
    return
  end
  local ok, err = pcall(images, view, first, last)
  if not ok then
    vim.notify("Codex image preview unavailable: " .. tostring(err), vim.log.levels.WARN)
  end
end

function M.detach(view)
  if view.math then
    view.math:detach()
  end
  M.clear_images(view)
end

function M.clear_images(view)
  for _, image in ipairs(view.images) do
    image:close()
  end
  view.images = {}
  markdown.clear(view)
end

return M
