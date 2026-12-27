-- Build context locally. Nothing is sent until the author submits a prompt.
local api = vim.api
local ui = require("codex_native.ui")
local M = {}
local MAX_TEXT = 256 * 1024
local MAX_IMAGE = 10 * 1024 * 1024
local images = { png = true, jpg = true, jpeg = true, webp = true, gif = true }

function M.path(cwd, name)
  if not name or name == "" or name:find("%c") then
    return
  end
  local root = vim.uv.fs_realpath(cwd)
  local abs = name:sub(1, 1) == "/" and name or vim.fs.joinpath(cwd, name)
  local path = vim.uv.fs_realpath(abs)
  if not root or not path then
    return
  end
  local prefix = root:gsub("/$", "") .. "/"
  if not vim.startswith(path, prefix) then
    return
  end
  local stat = vim.uv.fs_stat(path)
  if stat and stat.type == "file" then
    return path, path:sub(#prefix + 1), stat.size
  end
end

local function snapshot(label, text)
  if #text > MAX_TEXT then
    return nil, "Text exceeds 256 KiB. Attach a smaller selection."
  end
  if text:find("%z") or vim.fn.list2str(vim.fn.str2list(text, true), true) ~= text then
    return nil, "Only UTF-8 text or a supported image can be attached."
  end
  return { label = label, body = text }
end

function M.loaded(path)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local name = api.nvim_buf_get_name(buf)
      if name == path or (name ~= "" and vim.uv.fs_realpath(name) == path) then
        return buf
      end
    end
  end
end

local function buffer(buf, label)
  if not buf or not api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then
    return nil, "Open a file buffer first."
  end
  if api.nvim_buf_get_offset(buf, api.nvim_buf_line_count(buf)) > MAX_TEXT then
    return nil, "Buffer exceeds 256 KiB. Attach a selection instead."
  end
  local text = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  return snapshot(label .. (vim.bo[buf].modified and " (unsaved)" or ""), text)
end

local function file(s, name)
  local path, rel, size = M.path(s.cwd, name)
  if not path then
    return nil, "Choose a file inside this project: " .. name
  end
  if images[path:lower():match("%.([^./]+)$")] then
    if size > MAX_IMAGE then
      return nil, "Image exceeds 10 MiB: " .. rel
    end
    return { label = rel, path = path, input = { type = "localImage", path = path } }
  end
  -- Read loaded buffers in preference to stale content on disk.
  local buf = M.loaded(path)
  if buf then
    local item, err = buffer(buf, rel)
    if item then
      item.path = path
    end
    return item, err
  end
  if size > MAX_TEXT then
    return nil, "Text exceeds 256 KiB: " .. rel
  end
  local f = io.open(path, "rb")
  if not f then
    return nil, "Cannot read " .. rel
  end
  local text = f:read(MAX_TEXT + 1) or ""
  f:close()
  local item, err = snapshot(rel, text)
  if item then
    item.path = path
  end
  return item, err
end

local function location(buf)
  local path = api.nvim_buf_get_name(buf)
  return path ~= "" and vim.fn.fnamemodify(path, ":~:.") or ("[Buffer " .. buf .. "]")
end

local function diagnostics(buf)
  if not buf or not api.nvim_buf_is_loaded(buf) then
    return nil, "No source buffer."
  end
  local rows = {}
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    table.insert(
      rows,
      ("%d:%d %s %s"):format(d.lnum + 1, d.col + 1, vim.diagnostic.severity[d.severity] or "", d.message)
    )
  end
  if #rows == 0 then
    return nil, "No diagnostics for " .. location(buf)
  end
  return snapshot("Diagnostics · " .. location(buf), table.concat(rows, "\n"))
end

local function quickfix()
  local rows = {}
  for _, q in ipairs(vim.fn.getqflist()) do
    local name = q.bufnr > 0 and api.nvim_buf_is_valid(q.bufnr) and location(q.bufnr) or ""
    table.insert(rows, ("%s:%d:%d %s"):format(name, q.lnum, q.col, q.text))
  end
  if #rows == 0 then
    return nil, "Quickfix list is empty."
  end
  return snapshot("Quickfix", table.concat(rows, "\n"))
end

local function update(s)
  s.view.attachments = vim.tbl_map(function(item)
    return ui.single(item.label)
  end, s.attachments)
  s.view:status(s.view.state)
  local win = s.view.input
  if win and api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == s.view.draft then
    local labels = {}
    for _, item in ipairs(s.attachments) do
      table.insert(labels, ui.single(item.label))
    end
    api.nvim_win_set_config(win, {
      footer = #labels > 0 and " + " .. table.concat(labels, " · ") .. " "
        or " Ctrl-S send · Ctrl-F files · Ctrl-P menu ",
    })
  end
end
M.update = update

function M.add(s, item, err)
  if not item then
    return ui.warn(err)
  end
  if item.body and #item.body > MAX_TEXT then
    return ui.warn("Text exceeds 256 KiB.")
  end
  if s.switching or s.cli then
    return ui.warn("Wait for the current session.")
  end
  for i, old in ipairs(s.attachments) do
    if old.label == item.label or (item.path and old.path == item.path) then
      s.attachments[i] = item
      update(s)
      return true
    end
  end
  table.insert(s.attachments, item)
  update(s)
  return true
end

function M.manage(s)
  if #s.attachments == 0 then
    return ui.warn("No attachments queued.")
  end
  local choices = { { label = "Clear all attachments" } }
  for i, item in ipairs(s.attachments) do
    table.insert(choices, { label = "Remove  " .. item.label, index = i })
  end
  local pending = s.attachments
  ui.pick(
    "Next prompt · attachments",
    choices,
    ui.scoped(s, function(c)
      if pending ~= s.attachments then
        return
      end
      if c.index then
        table.remove(pending, c.index)
      else
        s.attachments = {}
      end
      update(s)
    end)
  )
end

function M.attach(s, kind, arg)
  local src = s.source
  if kind == "quickfix" then
    return M.add(s, quickfix())
  end
  if kind == "diagnostics" then
    return M.add(s, diagnostics(src))
  end
  if kind == "buffer" then
    if not src or not api.nvim_buf_is_loaded(src) then
      return ui.warn("Open a source buffer first.")
    end
    return M.add(s, buffer(src, location(src)))
  end
  if kind == "buffers" then
    local choices = {}
    for _, b in ipairs(api.nvim_list_bufs()) do
      if api.nvim_buf_is_loaded(b) and vim.bo[b].buflisted and vim.bo[b].buftype == "" then
        table.insert(choices, { buf = b, label = location(b) .. (vim.bo[b].modified and " [+]" or "") })
      end
    end
    return ui.pick(
      "Attach open buffer",
      choices,
      ui.scoped(s, function(c)
        if api.nvim_buf_is_loaded(c.buf) then
          M.add(s, buffer(c.buf, location(c.buf)))
        end
      end)
    )
  end
  if arg and arg ~= "" then
    return M.add(s, file(s, arg))
  end
  if vim.fn.executable("rg") ~= 1 then
    return vim.ui.input(
      { prompt = "Project file: ", completion = "file" },
      ui.scoped(s, function(path)
        if path and path ~= "" then
          M.add(s, file(s, path))
        end
      end)
    )
  end
  vim.system(
    { "rg", "--files", "-0", "--no-config" },
    { cwd = s.cwd },
    vim.schedule_wrap(ui.scoped(s, function(out)
      local choices = {}
      for path in (out.stdout or ""):gmatch("[^%z]+") do
        table.insert(choices, { path = path, label = ui.single(path) })
      end
      ui.pick(
        "Attach project file",
        choices,
        ui.scoped(s, function(c)
          M.add(s, file(s, c.path))
        end)
      )
    end))
  )
end

-- Only explicit @ paths outside code blocks are considered. Leave citations,
-- emails and unresolved prose references alone. Use @"path with spaces".
local function references(text)
  local names = {}
  local fence
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    local edge = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if edge then
      if not fence then
        fence = edge
      elseif vim.startswith(edge, fence) then
        fence = nil
      end
    elseif not fence then
      line = " " .. line:gsub("`[^`]*`", " ")
      for name in line:gmatch('%s@"([^"]+)"') do
        table.insert(names, name)
      end
      for name in line:gmatch('%s@([^%s"`]+)') do
        name = name:gsub("[,;:!?.%)%]]+$", "")
        if name:find("[./]") then
          table.insert(names, name)
        end
      end
    end
  end
  return names
end

function M.build(s, text, prompt)
  local items = vim.list_extend({}, s.attachments)
  local seen = {}
  for _, item in ipairs(items) do
    if item.path then
      seen[item.path] = true
    end
  end
  for _, name in ipairs(references(text)) do
    local real = M.path(s.cwd, name)
    if real and not seen[real] then
      local item, err = file(s, name)
      if not item then
        return nil, err
      end
      table.insert(items, item)
      seen[real] = true
    end
  end
  local input = { { type = "text", text = prompt, text_elements = {} } }
  local labels, bytes = {}, 0
  for _, item in ipairs(items) do
    table.insert(labels, ui.single(item.label))
    if item.input then
      if item.input.type == "localImage" then
        local path, _, size = M.path(s.cwd, item.path)
        if path ~= item.path or size > MAX_IMAGE then
          return nil, "Attachment unavailable or too large: " .. item.label
        end
      end
      table.insert(input, item.input)
    else
      bytes = bytes + #item.body
      if bytes > MAX_TEXT then
        return nil, "Combined context exceeds 256 KiB. Remove some attachments."
      end
      table.insert(input, {
        type = "text",
        text = "\n\n[Neovim context] " .. vim.json.encode({ source = item.label, text = item.body }),
        text_elements = {},
      })
    end
  end
  return input, #labels > 0 and ("Attached · " .. table.concat(labels, " · ")) or nil
end
return M
