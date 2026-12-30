-- Render one windowful. Page the two independent columns around their
-- selections so the project list and shortcuts stay in view.
local api = vim.api
local ns = api.nvim_create_namespace("harneov.home")
local M = {}

local function fit(text, width)
  width = math.max(0, width)
  if width == 0 then
    return ""
  end
  text = text:gsub("%c", " ")
  local n = vim.fn.strdisplaywidth(text)
  if n > width then
    text = vim.fn.strcharpart(text, 0, width - 1)
    while vim.fn.strdisplaywidth(text) >= width do
      text = vim.fn.strcharpart(text, 0, vim.fn.strchars(text) - 1)
    end
    text = text .. "…"
    n = vim.fn.strdisplaywidth(text)
  end
  return text .. (" "):rep(width - n)
end

local function stamp(row)
  if row.status then
    return row.status
  end
  local time = row.time
  if time == 0 then
    return "Saved"
  end
  return os.date(os.date("%Y%m%d", time) == os.date("%Y%m%d") and "%H:%M" or "%d %b %y", time)
end

local function offset(index, count, size)
  return math.max(0, math.min(count - size, index - math.ceil(size / 2)))
end

function M.render(s)
  local win, buf = s.win, s.buf
  local cols, height = api.nvim_win_get_width(win), api.nvim_win_get_height(win)
  local width = math.max(1, math.min(108, cols - (cols >= 60 and 6 or 2)))
  local margin = (" "):rep(math.max(0, math.floor((cols - width) / 2)))
  local split = s.workspace and width >= 70
  local left = split and math.floor(width * 0.26) or 0
  local right = split and width - left - 4 or width
  local lines, marks, cursor = {}, {}, nil
  local function line()
    table.insert(lines, margin)
  end
  local function put(str, size, hl, focus)
    local i = #lines
    local start = #lines[i]
    if focus then
      cursor = { i, start }
    end
    lines[i] = lines[i] .. fit(str, size)
    if hl then
      table.insert(marks, { i - 1, start, #lines[i], hl })
    end
  end
  local project = s.projects[s.project]
  local title = project and project.name or "All projects"
  if s.active then
    title = title .. "  /  Open"
  end
  local total = #s.rows
  local count = s.loading and "Loading…" or (total == 1 and "1 chat" or ("%d chats"):format(total))
  if s.error then
    count = "List error · ?"
  end
  if s.working > 0 then
    count = ("%d running  ·  "):format(s.working) .. count
  end
  local tall = height >= 18
  if tall then
    line()
  end
  if height >= 7 then
    line()
    put("❯_  HARNEOV", math.min(15, width), "Title")
    local size = width >= 28 and math.min(width - 15, vim.fn.strdisplaywidth(count)) or 0
    put(vim.fn.fnamemodify(s.root, ":~"), width - 15 - size, "Comment")
    put(count, size, "Special")
    line()
    put(("─"):rep(width), width, "NonText")
  end
  if tall then
    line()
  end
  local show_projects = s.workspace and (split or s.sidebar)
  local show_chats = split or not s.sidebar
  local pw = split and left or width
  local function divider()
    if split then
      put(" │  ", 4, "NonText")
    end
  end
  if height >= 5 then
    line()
    if show_projects then
      put("PROJECTS", pw, "Comment")
    end
    divider()
    if show_chats then
      local hint = right >= 39 and "n  New chat" or "n  New"
      put(title, right - #hint, "Title")
      put(hint, math.min(right, #hint), "Special")
    end
  end
  if tall then
    line()
  end
  local size = math.max(1, height - #lines - (tall and 5 or 2))
  s.page = size
  local first = offset(s.nav + 1, #s.projects + 1, size)
  local start = offset(s.index, total, size)
  local rows =
    math.min(size, math.max(1, show_projects and #s.projects + 1 or 0, show_chats and total or 0))
  s.targets = {}
  for i = 1, rows do
    line()
    local nav, idx = first + i - 1, start + i
    local target = {}
    s.targets[#lines] = target
    if show_projects then
      local p = s.projects[nav]
      local selected = s.sidebar and s.nav == nav
      local active = s.project == nav
      local name = nav == 0 and "All projects" or p and p.name
      if name then
        target.nav = nav
        local prefix = selected and "❯ " or active and "◆ " or "  "
        local suffix = p and p.working > 0 and ("  ● " .. p.working) or ""
        put(
          prefix .. name .. suffix,
          pw,
          selected and "PmenuSel" or active and "Special" or "Normal",
          selected
        )
      else
        put("", pw)
      end
    end
    divider()
    if show_chats then
      local row = s.rows[idx]
      if row then
        target.index = idx
        local selected = not s.sidebar and s.index == idx
        local time = stamp(row)
        local tw = right >= 31 and math.max(#time + 2, 10) or 0
        local group = selected and "PmenuSel" or nil
        local label = row.project.name
        local tag = not project and right >= 52 and math.min(18, math.floor(right / 4)) or 0
        local icon = row.busy and "● "
          or row.status and "○ "
          or row.thread.forkedFromId and "↳ "
          or "  "
        put(icon, math.min(2, right), group or (row.busy and "DiagnosticOk" or "Comment"), selected)
        put(label, tag, group or "Comment")
        local name = (not project and tag == 0) and label .. " / " .. row.title or row.title
        put(name, right - tw - tag - 2, group or "Normal")
        put(
          (" "):rep(math.max(0, tw - #time)) .. time,
          tw,
          group or (row.busy and "DiagnosticOk" or "Comment")
        )
      elseif i == 1 then
        put(
          s.loading and "Reading conversations…"
            or s.active and "No open chats. Press a for all."
            or "No chats yet. Press n to start.",
          right,
          "Comment",
          not s.sidebar
        )
      end
    end
  end
  if tall then
    line()
    line()
    local status = s.error
      or (
        project and vim.fn.fnamemodify(project.cwd, ":~")
        or ("%d projects  ·  Workspace chats run in the parent directory"):format(#s.projects - 1)
      )
    local pos = total > size and ("%d / %d"):format(s.index, total) or ""
    put(status, width - #pos, s.error and "DiagnosticWarn" or "Comment")
    put(pos, #pos, "Comment")
  end
  if height >= 4 then
    line()
    put(("─"):rep(width), width, "NonText")
    line()
    local keys = (
      s.workspace and "Tab projects   "
      or s.opts.workspace ~= false and "W workspace   "
      or ""
    ) .. "↵ open   n new   / search   p preview   R refresh   ? help   q back"
    if vim.fn.strdisplaywidth(keys) > width then
      keys = (s.workspace and "Tab switch  " or "") .. "n new  / find  ? help  q back"
    end
    put(keys, width, "Special")
  end
  s.divider = s.sidebar and not split and cols or split and #margin + left or 0
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, ns, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
  api.nvim_win_set_cursor(win, cursor or { 1, 0 })
end

return M
