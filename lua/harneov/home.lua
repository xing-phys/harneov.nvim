local api = vim.api
local controls = require("harneov.controls")
local history = require("harneov.history")
local workspace = require("harneov.workspace")
local ui = require("harneov.ui")
local render = require("harneov.home_view").render
local M = {}
local homes = {}

local function visible(s)
  return api.nvim_win_is_valid(s.win) and api.nvim_win_get_buf(s.win) == s.buf
end

local function focused(s)
  return visible(s) and api.nvim_get_current_win() == s.win
end

local function compare(a, b)
  if a.busy ~= b.busy then
    return a.busy
  end
  if a.visit ~= b.visit then
    return a.visit > b.visit
  end
  if a.time ~= b.time then
    return a.time > b.time
  end
  return a.key < b.key
end

-- Saved history is a snapshot. Overlay current buffers so an empty new
-- thread is visible immediately and busy conversations never appear twice.
local function update(s, force)
  local live = {}
  for i, p in ipairs(s.projects) do
    local chats = {}
    for _, session in ipairs(require("harneov").live(p.cwd)) do
      table.insert(chats, {
        id = session.thread,
        name = session.name,
        visited = session.visited,
        busy = session.busy == true,
        waiting = session.questions ~= nil,
        buf = session.view.buf,
      })
    end
    live[i] = chats
  end
  if not force and vim.deep_equal(live, s.live) then
    return
  end
  s.live = live
  local selected = s.rows[s.index]
  s.rows, s.all, s.working = {}, {}, 0
  for i, p in ipairs(s.projects) do
    local seen = {}
    p.working = 0
    local function add(thread, open)
      if seen[thread.id] or thread.attachedToThreadId or thread.ephemeral then
        return
      end
      seen[thread.id] = true
      local busy = open and thread.busy or false
      local status = open and (thread.waiting and "Question" or busy and "Working" or "Open") or nil
      if busy then
        s.working = s.working + 1
        p.working = p.working + 1
      end
      local row = {
        key = p.cwd .. "\0" .. thread.id,
        thread = thread,
        project = p,
        title = history.title(thread),
        status = status,
        busy = busy,
        visit = thread.visited or 0,
        time = thread.updatedAt or thread.createdAt or 0,
      }
      table.insert(s.all, row)
      if (s.project == 0 or i == s.project) and (not s.active or open) then
        table.insert(s.rows, row)
      end
    end
    for _, thread in ipairs(live[i]) do
      add(thread, true)
    end
    for _, thread in ipairs(p.saved or {}) do
      add(thread, false)
    end
  end
  table.sort(s.rows, compare)
  s.index = 1
  if selected then
    for i, row in ipairs(s.rows) do
      if row.key == selected.key then
        s.index = i
        break
      end
    end
  end
  render(s)
end

local function stop(s)
  s.token = nil
  if s.reader then
    s.reader:close()
  end
end

local function refresh(s)
  stop(s)
  local token = {}
  s.token = token
  local function valid()
    return s.token == token and visible(s)
  end
  local previous = s.projects[s.project]
  local cache = {}
  for _, p in ipairs(s.projects) do
    cache[p.cwd] = p.saved
  end
  s.projects = workspace.projects(s.root, s.workspace)
  s.project = s.workspace and 0 or 1
  for i, p in ipairs(s.projects) do
    p.saved = cache[p.cwd]
    if previous and previous.cwd == p.cwd then
      s.project = i
    end
  end
  s.nav = s.project
  vim.b[s.buf].harneov_cwd = s.project == 0 and s.root or s.projects[s.project].cwd
  s.loading, s.error = true, nil
  update(s, true)
  local function failed(err)
    if not valid() then
      return
    end
    s.loading, s.error = false, ui.single(err)
    render(s)
  end
  s.reader = controls.reader(s.opts.cmd, s.root, function(client)
    local function read(i)
      local p = s.projects[i]
      if not p then
        client:close()
        s.loading = false
        return update(s, true)
      end
      controls.list(client, p.cwd, nil, valid, function(rows, err)
        if err then
          s.error = p.name .. " · " .. ui.single(err)
        else
          p.saved = vim.tbl_filter(function(t)
            return t.cwd == p.cwd
          end, rows)
        end
        read(i + 1)
      end)
    end
    read(1)
  end, failed)
  local function tick()
    if not valid() then
      return
    end
    update(s, false)
    vim.defer_fn(tick, 500)
  end
  vim.defer_fn(tick, 500)
end

local function open(s, p, thread)
  if not focused(s) then
    return
  end
  if vim.fn.isdirectory(p.cwd) == 0 then
    return ui.warn("Directory removed. Press R to refresh.")
  end
  s.open(p.cwd, thread)
end

local function new(s)
  local project = s.projects[s.sidebar and s.nav or s.project]
  if project then
    return open(s, project)
  end
  local choices = {}
  for _, p in ipairs(s.projects) do
    table.insert(choices, { label = p.name .. "  ·  " .. vim.fn.fnamemodify(p.cwd, ":~"), project = p })
  end
  ui.pick("Start chat in", choices, function(choice)
    open(s, choice.project)
  end)
end

local function select_row(s)
  if s.sidebar then
    s.project, s.sidebar = s.nav, false
    vim.b[s.buf].harneov_cwd = s.project == 0 and s.root or s.projects[s.project].cwd
    s.rows = {}
    return update(s, true)
  end
  local row = s.rows[s.index]
  if row then
    open(s, row.project, row.thread)
  end
end

local function move(s, n)
  if s.sidebar then
    s.nav = math.max(0, math.min(#s.projects, s.nav + n))
  else
    s.index = math.max(1, math.min(#s.rows, s.index + n))
  end
  render(s)
end

local function search(s)
  table.sort(s.all, compare)
  local choices = {}
  for _, row in ipairs(s.all) do
    table.insert(choices, { label = row.project.name .. "   " .. row.title, row = row })
  end
  ui.pick("Find a conversation", choices, function(choice)
    open(s, choice.row.project, choice.row.thread)
  end)
end

local function panel(s, title, lines)
  return ui.panel({ cwd = s.root, view = { buf = s.buf } }, title, lines, { width = 80 })
end

local function preview(s)
  local row = s.rows[s.index]
  if not row or s.sidebar then
    return
  end
  local lines = { row.project.cwd, "", row.title, "" }
  local thread = row.thread
  if thread.buf and api.nvim_buf_is_loaded(thread.buf) then
    vim.list_extend(lines, api.nvim_buf_get_lines(thread.buf, 1, -1, false))
  else
    table.insert(lines, thread.preview or "No saved preview. Press Enter to open the conversation.")
  end
  local p = panel(s, "Conversation preview", lines)
  p.key("<CR>", function()
    p.close()
    open(s, row.project, thread)
  end)
end

local function bindings(s)
  local function map(key, fn, desc)
    vim.keymap.set("n", key, fn, { buffer = s.buf, nowait = true, silent = true, desc = desc })
  end
  local function back()
    local buf = api.nvim_buf_is_valid(s.origin) and s.origin or api.nvim_create_buf(true, false)
    api.nvim_win_set_buf(s.win, buf)
    api.nvim_buf_delete(s.buf, { force = true })
  end
  map("q", back, "Back to previous buffer")
  map("<Esc>", back, "Back to previous buffer")
  map("j", function()
    move(s, vim.v.count1)
  end, "Next")
  map("k", function()
    move(s, -vim.v.count1)
  end, "Previous")
  map("<Down>", function()
    move(s, 1)
  end, "Next")
  map("<Up>", function()
    move(s, -1)
  end, "Previous")
  map("<C-d>", function()
    move(s, s.page)
  end, "Page down")
  map("<C-u>", function()
    move(s, -s.page)
  end, "Page up")
  map("gg", function()
    move(s, -math.huge)
  end, "First")
  map("G", function()
    move(s, math.huge)
  end, "Last")
  map("<CR>", function()
    select_row(s)
  end, "Open selection")
  map("n", function()
    new(s)
  end, "New conversation")
  map("/", function()
    search(s)
  end, "Find a conversation")
  map("p", function()
    preview(s)
  end, "Preview conversation")
  map("a", function()
    s.active = not s.active
    s.sidebar = false
    update(s, true)
  end, "Toggle open conversations")
  map("<leader>an", function()
    new(s)
  end, "New conversation in project")
  map("R", function()
    refresh(s)
  end, "Reload projects and history")
  map("<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    local target = s.targets[pos.line]
    if not target then
      return
    end
    if pos.wincol <= s.divider then
      if not target.nav then
        return
      end
      s.sidebar, s.nav = true, target.nav
    elseif target.index then
      s.sidebar, s.index = false, target.index
    else
      return
    end
    select_row(s)
  end, "Open selection")
  if s.workspace then
    local function side(enable)
      s.sidebar, s.nav = enable, s.project
      render(s)
    end
    map("<Tab>", function()
      side(not s.sidebar)
    end, "Switch projects / conversations")
    map("h", function()
      side(true)
    end, "Projects")
    map("l", function()
      if s.sidebar then
        select_row(s)
      end
    end, "Show project")
    map("t", function()
      local p = s.projects[s.sidebar and s.nav or s.project]
      if not p then
        return ui.warn("Select a project first.")
      end
      vim.cmd.tabnew()
      vim.cmd.tcd(vim.fn.fnameescape(p.cwd))
    end, "Open project in a new tab")
  else
    map("W", function()
      local root = workspace.root(s.opts)
      if root then
        require("harneov").home(root)
      end
    end, "Show workspace")
  end
  map("?", function()
    panel(s, "Harneov home", {
      "j / k     Move down / up       gg / G     First / last",
      "Ctrl-D    Page down            Ctrl-U     Page up",
      "Enter     Open selection       n          New conversation",
      "/         Search all chats     p          Preview selected chat",
      "a         Show open chats only or return to all conversations",
      "R         Reload history       q          Back to previous buffer",
      "",
      s.workspace and "Tab or h   Browse projects      Enter or l   Show project"
        or "W         Open the configured workspace",
      s.workspace and "t          Edit project in a new tab with its own directory" or "",
      "",
      "● Working    ○ Open    ↳ Branch",
      "Press gH in a chat to return here.",
      s.error or "",
    })
  end, "Home shortcuts")
end

function M.refresh()
  local s = homes[api.nvim_get_current_buf()]
  if s then
    refresh(s)
    return true
  end
end

function M.return_to(buf)
  if buf and homes[buf] then
    api.nvim_set_current_buf(buf)
    return true
  end
end

function M.show(root, workspace_mode, opts, open_chat)
  local origin = api.nvim_get_current_buf()
  local previous = homes[origin]
  if previous and previous.root == root and previous.workspace == workspace_mode then
    return refresh(previous)
  end
  local buf = api.nvim_create_buf(false, true)
  local s = {
    buf = buf,
    root = root,
    workspace = workspace_mode,
    opts = opts,
    open = open_chat,
    origin = origin,
    projects = {},
    rows = {},
    project = 0,
    index = 1,
    sidebar = false,
  }
  homes[buf] = s
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].undolevels = -1
  vim.bo[buf].filetype = "harneov_home"
  api.nvim_buf_set_name(buf, "harneov://home/" .. buf)
  bindings(s)
  local group = api.nvim_create_augroup("HarneovHome" .. buf, {})
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    buffer = buf,
    callback = function()
      s.win = api.nvim_get_current_win()
      local wo = vim.wo[s.win][0]
      wo.number, wo.relativenumber, wo.wrap, wo.spell, wo.list = false, false, false, false, false
      wo.signcolumn, wo.foldcolumn, wo.foldenable, wo.cursorline, wo.winbar = "no", "0", false, false, ""
      wo.scrolloff = 0
      refresh(s)
    end,
  })
  api.nvim_create_autocmd("BufWinLeave", {
    group = group,
    buffer = buf,
    callback = function()
      stop(s)
    end,
  })
  api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
    group = group,
    callback = function()
      if visible(s) then
        render(s)
      end
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    callback = function()
      stop(s)
      homes[buf] = nil
      api.nvim_del_augroup_by_id(group)
    end,
  })
  api.nvim_set_current_buf(buf)
  return buf
end

return M
