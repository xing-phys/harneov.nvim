local api = vim.api
local ui = require("harneov.ui")
local context = require("harneov.context")
local M = {}

-- Honor autoread for reported patches. Never reload a dirty buffer.
function M.refresh(s, changes)
  for _, change in ipairs(changes) do
    local path = context.path(s.cwd, change.kind.move_path or change.path)
    local buf = path and context.loaded(path)
    if buf and not vim.bo[buf].modified and vim.api.nvim_get_option_value("autoread", { buf = buf }) then
      vim.cmd("silent! checktime " .. buf)
    end
  end
end

-- Open existing project files only. Never interpolate a server path into Ex.
function M.jump(s, name, row, col)
  local path = context.path(s.cwd, name)
  if not path then
    return ui.warn("No such project file: " .. name)
  end
  if s.panel and s.panel.valid() then
    s.panel.close()
  end
  local buf = context.loaded(path) or vim.fn.bufadd(path)
  local win = vim.fn.bufwinid(buf)
  if s.view.layout == "float" then
    require("harneov.window").hide(s.view)
  end
  if win ~= -1 and api.nvim_win_is_valid(win) then
    api.nvim_set_current_win(win)
  elseif api.nvim_get_current_buf() == s.view.buf or vim.bo.modified then
    api.nvim_open_win(buf, true, { split = "left" })
  else
    api.nvim_set_current_buf(buf)
  end
  s.source = buf
  if row then
    row = math.max(1, math.min(tonumber(row), api.nvim_buf_line_count(buf)))
    local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
    api.nvim_win_set_cursor(0, { row, math.min(#line, math.max(0, (tonumber(col) or 1) - 1)) })
  end
end

local function remote()
  return vim.env.SSH_CONNECTION or vim.env.SSH_TTY
end

local function follow_url(url)
  if not remote() then
    local _, err = vim.ui.open(url)
    if err then
      ui.warn(err)
    end
    return
  end

  vim.fn.setreg('"', url, "v")
  local fallback = "URL saved in the unnamed register. Clipboard error: "
  local sent = "Sent URL to terminal clipboard"
  if vim.env.TMUX then
    -- tmux's default set-clipboard=external ignores OSC 52 from applications.
    -- Let tmux write to the client and keep the URL out of process arguments.
    if vim.fn.executable("tmux") == 0 then
      return ui.warn(fallback .. "tmux executable missing")
    end
    vim.system({ "tmux", "load-buffer", "-w", "-" }, { stdin = url, text = true }, vim.schedule_wrap(function(result)
      if result.code == 0 then
        vim.notify(sent)
      else
        ui.warn(fallback .. vim.trim(result.stderr or "tmux failed"))
      end
    end))
  else
    local ok, err = pcall(require("vim.ui.clipboard.osc52").copy("+"), { url })
    if ok then
      vim.notify(sent)
    else
      ui.warn(fallback .. tostring(err))
    end
  end
end

local function in_link(line, col)
  local i = 1
  while true do
    local a, b, target = line:find("%[[^%]]*%](%b())", i)
    if not a then
      return
    end
    if col >= a and col <= b then
      return target:sub(2, -2)
    end
    i = b + 1
  end
end

function M.link(s, allow_url)
  local record = s.view.tools[api.nvim_win_get_cursor(0)[1]]
  if record and record.path then
    return M.jump(s, record.path)
  end
  local col = api.nvim_win_get_cursor(0)[2] + 1
  local line = api.nvim_get_current_line()
  local dest = in_link(line, col)
  if not dest then
    local key
    for start, x, finish in line:gmatch("()%[([^%]]+)%]()") do
      if col >= start and col < finish then
        key = x
      end
    end
    if key then
      for i, raw in ipairs(api.nvim_buf_get_lines(s.view.buf, 0, -1, false)) do
        if vim.startswith(raw, "[" .. key .. "]:") then
          vim.cmd("normal! m'")
          api.nvim_win_set_cursor(0, { i, 0 })
          return
        end
      end
    end
    dest = vim.fn.expand("<cWORD>"):gsub("^[`%(]", ""):gsub("[`,;%.]*$", "")
    -- Drop a surrounding prose delimiter, but keep balanced URL parentheses.
    if dest:sub(-1) == ")" and not dest:find("%b()$") then
      dest = dest:sub(1, -2)
    end
  end
  dest = dest:gsub("^<(.-)>$", "%1")
  if dest:match("^https?://") then
    if allow_url then
      follow_url(dest)
    else
      ui.warn(remote() and "Press gx to copy this URL." or "Press gx to open this web link.")
    end
    return
  end
  dest = vim.uri_decode(dest)
  local name, row, colnum = dest:match("^(.-):(%d+):(%d+)$")
  if not name then
    name, row = dest:match("^(.-)#L(%d+)")
  end
  if not name then
    name, row = dest:match("^(.-):(%d+)$")
  end
  M.jump(s, name or dest, row, colnum)
end

function M.yank_code(s)
  local row = api.nvim_win_get_cursor(0)[1]
  local fence, start
  local lines = api.nvim_buf_get_lines(s.view.buf, 0, -1, false)
  for n, line in ipairs(lines) do
    local edge = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if edge then
      if not fence then
        fence, start = edge, n
      elseif vim.startswith(edge, fence) then
        if row >= start and row <= n then
          local code = table.concat(lines, "\n", start + 1, n - 1)
          vim.fn.setreg('"', code)
          vim.notify("Copied code to the unnamed register")
          return
        end
        fence = nil
      end
    end
  end
  ui.warn("Put the cursor in a fenced code block.")
end

function M.quickfix(s)
  local items = {}
  for _, name in ipairs(vim.tbl_keys(s.changes)) do
    local path = context.path(s.cwd, name)
    if path then
      table.insert(items, { filename = path, lnum = 1, text = s.changes[name] })
    end
  end
  if #items == 0 then
    return ui.warn("No changed project files to open.")
  end
  table.sort(items, function(a, b)
    return a.filename < b.filename
  end)
  vim.fn.setqflist({}, " ", { title = "Codex changes", items = items })
  if s.view.layout == "float" then
    require("harneov.window").hide(s.view)
  end
  vim.cmd.copen()
end

function M.compare(s, name)
  if not name or name == "" then
    if not s.source or not api.nvim_buf_is_valid(s.source) then
      return ui.warn("Specify a tracked file.")
    end
    name = api.nvim_buf_get_name(s.source)
  end
  local path, rel = context.path(s.cwd, name)
  if not path then
    return ui.warn("Choose an existing project file.")
  end
  -- HEAD:./ is relative to the command's cwd even in a repository subdirectory.
  local result = vim.system({ "git", "show", "HEAD:./" .. rel }, { cwd = s.cwd, text = true }):wait(5000)
  if result.code ~= 0 or not result.stdout then
    return ui.warn("No HEAD version for " .. rel)
  end
  if #result.stdout > 2048 * 1024 or result.stdout:find("%z") then
    return ui.warn("Select a small text file.")
  end
  local target = vim.fn.bufadd(path)
  vim.fn.bufload(target)
  if not api.nvim_buf_is_loaded(target) then
    return ui.warn("Could not load " .. rel)
  end
  vim.cmd.tabnew()
  local left = api.nvim_get_current_buf()
  vim.bo[left].buftype = "nofile"
  vim.bo[left].bufhidden = "wipe"
  vim.bo[left].swapfile = false
  vim.bo[left].modeline = false
  api.nvim_buf_set_lines(
    left,
    0,
    -1,
    false,
    vim.split(result.stdout:gsub("\n$", ""), "\n", { plain = true })
  )
  vim.bo[left].modifiable = false
  vim.bo[left].syntax = vim.bo[target].syntax
  vim.wo[0][0].winbar = " HEAD  ·  " .. rel:gsub("%%", "%%%%")
  vim.cmd.diffthis()
  api.nvim_open_win(target, true, { split = "right" })
  vim.cmd.diffthis()
end
return M
