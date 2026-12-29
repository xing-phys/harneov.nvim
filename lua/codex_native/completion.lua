-- Native insert completion, scoped to one draft and its session directory.
local api = vim.api
local M = {}

local function before_cursor()
  return api.nvim_get_current_line():sub(1, api.nvim_win_get_cursor(0)[2])
end

local function token(line, manual)
  local padded = " " .. line
  local path = padded:match('%s@("[^"]*)$') or padded:match('%s@([^%s"`]*)$')
  if path then
    return path, true
  end
  if manual then
    return padded:match('%s("[^"]*)$') or padded:match("%S+$")
  end
end

local function candidates(root, raw, mention, files)
  local path = raw:gsub('^"', "")
  local parent, prefix = path:match("^(.-)([^/]*)$")
  local dir = vim.uv.fs_realpath(vim.fs.joinpath(root, parent))
  if path:sub(1, 1) == "/" or not dir or (dir ~= root and not vim.startswith(dir, root .. "/")) then
    return {}
  end
  local items = {}
  local function add(name, folder)
    if name:find('[%c"]') then
      return
    end
    local word = name
    if raw:sub(1, 1) == '"' or name:find("%s") or (mention and not name:find("[./]")) then
      word = '"' .. name .. (folder and "" or '"')
    end
    table.insert(items, { word = word, abbr = name, kind = folder and "Dir" or "File" })
  end
  for name, kind in vim.fs.dir(dir) do
    if vim.startswith(name:lower(), prefix:lower()) and (prefix ~= "" or name:sub(1, 1) ~= ".") then
      if kind == "directory" then
        add(parent .. name .. "/", true)
      elseif kind == "file" then
        add(parent .. name, false)
      end
    end
  end
  if #items == 0 and files and parent == "" and prefix ~= "" then
    for _, name in ipairs(vim.fn.matchfuzzy(files, prefix, { limit = 30 })) do
      add(name, false)
    end
    return items
  end
  table.sort(items, function(a, b)
    if a.kind ~= b.kind then
      return a.kind == "File"
    end
    return a.abbr < b.abbr
  end)
  return items
end

local function keys(sequence)
  api.nvim_feedkeys(vim.keycode(sequence), "in", false)
end

function M.setup(buf, cwd)
  local root = vim.uv.fs_realpath(cwd)
  vim.bo[buf].completeopt = "menu,menuone,noinsert,noselect"
  local last_row, last, files, indexing, pending
  local show
  local function index(line, manual)
    pending = { line = line, manual = manual }
    if indexing then
      return
    end
    indexing = true
    vim.system({ "rg", "--files", "-0", "--no-config" }, { cwd = cwd }, vim.schedule_wrap(function(out)
      files = vim.split(out.stdout or "", "\0", { plain = true, trimempty = true })
      indexing = false
      if pending and api.nvim_get_current_buf() == buf and api.nvim_get_mode().mode == "i"
        and before_cursor() == pending.line then
        last = nil
        show(pending.manual)
      end
    end))
  end
  api.nvim_create_autocmd("InsertLeave", {
    buffer = buf,
    callback = function()
      last, pending, files = nil, nil, nil
    end,
  })
  show = function(manual)
    local line = before_cursor()
    local row = api.nvim_win_get_cursor(0)[1]
    if not manual and row == last_row and line == last then
      return
    end
    last_row, last, pending = row, line, nil
    local raw, mention = token(line, manual)
    if not raw or not root then
      if manual then
        keys("<Tab>")
      end
      return
    end
    local items = candidates(root, raw, mention, files)
    if #items == 0 and not files and not raw:find("/") and vim.fn.executable("rg") == 1 then
      return index(line, manual)
    end
    if not manual and #items == 1 and items[1].word == raw then
      return
    end
    if #items > 0 then
      vim.fn.complete(#line - #raw + 1, items)
      if manual then
        keys(#items == 1 and "<C-n><C-y>" or "<C-n>")
      end
    elseif manual then
      keys("<Tab>")
    end
  end

  api.nvim_create_autocmd({ "TextChangedI", "TextChangedP" }, {
    buffer = buf,
    callback = function()
      if vim.fn.complete_info({ "selected" }).selected == -1 then
        show(false)
      end
    end,
  })
  vim.keymap.set("i", "<Tab>", function()
    if vim.fn.pumvisible() == 1 then
      keys(vim.fn.complete_info().selected == -1 and "<C-n><C-y>" or "<C-y>")
    else
      show(true)
    end
  end, { buffer = buf, desc = "Complete project path" })
  for key, action in pairs({ ["<S-Tab>"] = "<C-p>", ["<Esc>"] = "<C-e>" }) do
    vim.keymap.set("i", key, function()
      return vim.fn.pumvisible() == 1 and action or key
    end, { buffer = buf, expr = true })
  end
end

return M
