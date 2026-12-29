local api = vim.api
local ts = vim.treesitter
local M = {}
local ns = api.nvim_create_namespace("codex_native.markdown")
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))))
local renderer = vim.fs.joinpath(root, "scripts", "mermaid.mjs")

function M.available()
  return vim.fn.executable("node") == 1
    and vim.fn.filereadable(vim.fs.joinpath(root, "node_modules", "beautiful-mermaid", "package.json"))
      == 1
end

-- Keep the Markdown intact for yanking, following references and edit history.
local function table_layout(buf, node)
  local rows, widths = {}, {}
  for row in node:iter_children() do
    if row:named() then
      local cells = {}
      for cell in row:iter_children() do
        if cell:type() == "pipe_table_cell" or cell:type() == "pipe_table_delimiter_cell" then
          local index = #cells + 1
          local r, c, _, last = cell:range()
          local width = vim.fn.strdisplaywidth(ts.get_node_text(cell, buf))
          if width > 120 or index > 30 then
            return
          end
          widths[index] = math.max(width, widths[index] or 0)
          cells[index] = { r, c, last, width }
        end
      end
      if #cells > 0 then
        table.insert(rows, cells)
      end
    end
  end
  for i, row in ipairs(rows) do
    for j, cell in ipairs(row) do
      local r, c, last, width = unpack(cell)
      local gap = widths[j] - width
      if i <= 2 then
        api.nvim_buf_set_extmark(
          buf,
          ns,
          r,
          c,
          { end_col = last, hl_group = i == 1 and "Title" or "NonText", priority = 130 }
        )
      end
      if gap > 0 then
        api.nvim_buf_set_extmark(buf, ns, r, last, {
          virt_text = { { string.rep(i == 2 and "─" or " ", gap), "NonText" } },
          virt_text_pos = "inline",
        })
      end
    end
  end
end

-- Run one renderer at a time. Session switches invalidate outstanding work.
local function pump(view, state)
  if state.job or #state.queue == 0 or view.diagrams ~= state then
    return
  end
  local task = table.remove(state.queue, 1)
  state.job = vim.system(
    { "node", "--max-old-space-size=128", renderer },
    { stdin = task.text, cwd = root, timeout = 8000 },
    vim.schedule_wrap(function(out)
      state.job = nil
      if view.diagrams ~= state or not api.nvim_buf_is_loaded(view.buf) then
        return
      end
      if out.code == 0 and out.stdout and out.stdout:sub(1, 4) == "\137PNG" then
        local file = vim.fn.tempname() .. ".png"
        local f = io.open(file, "wb")
        if f then
          f:write(out.stdout)
          f:close()
          table.insert(state.files, file)
          pcall(task.place, view, file, task.row, 0, task.row, task.col)
        end
      else
        api.nvim_buf_set_extmark(
          view.buf,
          ns,
          task.row,
          0,
          { virt_text = { { "Diagram unavailable · showing source", "Comment" } } }
        )
      end
      pump(view, state)
    end)
  )
end

-- TextChanged only fires for the current buffer. Refresh visible background
-- chats too, and bypass the debounce once the final text is authoritative.
function M.refresh(buf, final)
  if not vim.b[buf].codex_render_markdown then
    return
  end
  local md = require("render-markdown")
  if md.get(buf) then
    md.render({ buf = buf, force = final })
  end
end

local query
function M.decorate(view, first, last, text, place)
  M.refresh(view.buf, true)
  local tables = not vim.b[view.buf].codex_render_markdown and text:find("|", 1, true)
  if not tables and not text:find("mermaid", 1, true) then
    return
  end
  local parser = ts.get_parser(view.buf, "markdown")
  if not parser then
    return
  end
  query = query
    or ts.query.parse(
      "markdown",
      [[
    (pipe_table) @table
    (fenced_code_block
       (info_string (language) @lang)
       (code_fence_content) @body
       (#eq? @lang "mermaid")) @diagram
  ]]
    )
  local tree = parser:parse({ first, last })[1]
  if not tree then
    return
  end
  for _, match in query:iter_matches(tree:root(), view.buf, first, last, { all = true }) do
    local nodes = {}
    for id, list in pairs(match) do
      nodes[query.captures[id]] = list[1]
    end
    if tables and nodes.table then
      table_layout(view.buf, nodes.table)
    elseif nodes.diagram and view.opts.images and view.opts.diagrams ~= false and M.available() then
      local r, _, end_row, end_col = nodes.diagram:range()
      local row = end_col == 0 and end_row - 1 or end_row
      local src = ts.get_node_text(nodes.body, view.buf)
      if r >= first and row < last and #src <= 20000 then
        local line = api.nvim_buf_get_lines(view.buf, row, row + 1, false)[1]
        view.diagrams = view.diagrams or { queue = {}, files = {} }
        table.insert(view.diagrams.queue, { text = src, row = row, col = #line, place = place })
        pump(view, view.diagrams)
      end
    end
  end
end

function M.clear(view)
  if api.nvim_buf_is_loaded(view.buf) then
    api.nvim_buf_clear_namespace(view.buf, ns, 0, -1)
  end
  local state = view.diagrams
  view.diagrams = nil
  if state then
    if state.job then
      pcall(state.job.kill, state.job, 15)
    end
    for _, path in ipairs(state.files) do
      vim.fn.delete(path)
    end
  end
end
return M
