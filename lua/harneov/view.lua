local api = vim.api
local render = require("harneov.render")
local ns = api.nvim_create_namespace("harneov")
local View = {}
View.__index = View

local function lines(text)
  return vim.split(text:gsub("\r\n", "\n"), "\n", { plain = true })
end

function View:set_title(title, owner)
  title = title ~= "" and title or "New conversation"
  self.title = title
  self.owner = owner
  local b = vim.b[self.buf]
  b.harneov_title, b.harneov_owner_id, b.harneov_parent_id = title, owner, self.parent
  -- Duplicate titles are common after a fork. Buffer pickers show the
  -- human-readable tail, while the URI remains unique even before thread/start.
  local tail = vim.fn.strcharpart(title:gsub("[/\\]", "∕"), 0, 96)
  local name = ("harneov://%d/%s%s"):format(self.buf, owner and "↳ " or "", tail)
  if api.nvim_buf_get_name(self.buf) ~= name then
    api.nvim_buf_set_name(self.buf, name)
  end
end

function View:latest()
  if self.win and api.nvim_win_is_valid(self.win) and api.nvim_win_get_buf(self.win) == self.buf then
    api.nvim_win_set_cursor(self.win, { api.nvim_buf_line_count(self.buf), 0 })
  end
end

-- The final empty line carries status in virtual text. Follow output only in
-- windows that were already at the end, so reading history is uninterrupted.
function View:replace(first, last, content)
  local count = api.nvim_buf_line_count(self.buf)
  local follow = {}
  for _, win in ipairs(vim.fn.win_findbuf(self.buf)) do
    if api.nvim_win_get_cursor(win)[1] == count then
      table.insert(follow, win)
    end
  end
  vim.bo[self.buf].modifiable = true
  api.nvim_buf_set_lines(self.buf, first, last, true, content)
  vim.bo[self.buf].modifiable = false
  for _, win in ipairs(follow) do
    api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(self.buf), 0 })
  end
end

-- Use a buffer-local window bar so the model stays visible while scrolling.
-- Escape statusline directives in model names supplied by the server.
function View:bar(model, effort, remaining, id, mode, policy, pending)
  local info = { model or "Default model", effort or "auto" }
  if mode == "plan" then
    table.insert(info, 1, "PLAN")
  end
  if policy then
    table.insert(info, policy == "read" and "read-only" or "ask")
  end
  if remaining then
    table.insert(info, ("~%d%% context left"):format(remaining))
  end
  if pending then
    table.insert(info, 1, "Question pending · a to answer")
  end
  self.winbar = " "
    .. table.concat(info, "  ·  "):gsub("%%", "%%%%"):gsub("%c", " ")
    .. "%= "
    .. id:sub(-6):gsub("%%", "%%%%"):gsub("%c", " ")
    .. " "
  vim.b[self.buf].harneov_thread_id = id
  for _, win in ipairs(vim.fn.win_findbuf(self.buf)) do
    vim.wo[win][0].winbar = self.winbar
  end
end

function View:status(value)
  self.state = value
  local status = {
    { value, "Title" },
    { "   i ", "Identifier" },
    { "ask", "Comment" },
    { "   s ", "Identifier" },
    { "sessions", "Comment" },
    { "   ? ", "Identifier" },
    { "menu", "Comment" },
    { "   q ", "Identifier" },
    { "hide", "Comment" },
  }
  if self.passage then
    local text = value
      .. "   ·   "
      .. self.passage.label
      .. (self.passage.proposal and "   ·   :HarneovApply" or "")
      .. "   ·   :HarneovDismiss"
    status = { { text, "Comment" } }
  end
  local extra = {}
  for _, steer in ipairs(self.pending_steers or {}) do
    table.insert(extra, { { "Sending guidance…", "Title" } })
    for _, line in ipairs(lines(steer.text)) do
      table.insert(extra, { { line, "Identifier" } })
    end
  end
  if self.queue and #self.queue > 0 then
    local label = self.queue.paused and "Queue paused" or "Queued"
    table.insert(extra, { { ("%s (%d) · Q manage"):format(label, #self.queue), "Title" } })
    for i = 1, math.min(#self.queue, 3) do
      table.insert(extra, { { (" %d. %s"):format(i, self.queue[i].text:gsub("%s+", " ")), "Comment" } })
    end
  end
  if self.parent then
    local relation = self.owner and "Side chat of " or "Branched from "
    table.insert(extra, { { relation .. self.parent:sub(-6) .. "  ·  gP return", "Special" } })
  end
  if self.attachments and #self.attachments > 0 then
    table.insert(extra, { { "+ " .. table.concat(self.attachments, " · "), "Special" } })
  end
  self.footer = api.nvim_buf_set_extmark(self.buf, ns, api.nvim_buf_line_count(self.buf) - 1, 0, {
    id = self.footer,
    virt_lines = extra,
    virt_lines_above = true,
    virt_text = status,
    virt_text_pos = "overlay",
  })
end

local prompts = { You = true, ["Revision request"] = true, ["Guidance sent during turn"] = true }
local colors = { Codex = "Title", Error = "DiagnosticError", Image = "Special" }

function View:label(row, label, turn, end_row)
  table.insert(self.headers, { row = row, label = label, turn = turn })
  local prompt = prompts[label]
  local color = prompt and "Identifier" or colors[label] or "Comment"
  api.nvim_buf_set_extmark(self.buf, ns, row, 0, {
    end_col = #label,
    hl_group = color,
    priority = 200,
    virt_text = { { prompt and "› " or "◆ ", color } },
    virt_text_pos = "inline",
  })
  if prompt then
    -- Keep Markdown syntax visible and exclude replies inserted at the boundary.
    api.nvim_buf_set_extmark(self.buf, ns, row + 2, 0, {
      end_row = end_row,
      end_col = 0,
      end_right_gravity = false,
      hl_group = color,
      priority = 90,
    })
  end
end

-- Use actual message boundaries, including restored replies. Markdown may
-- itself contain the words "Codex" or "You" on a line of their own.
function View:message_at(first, last)
  for i = #self.headers, 1, -1 do
    local header = self.headers[i]
    if header.row <= (last or first) then
      if first >= header.row + 2 then
        return header
      end
      break
    end
  end
end

function View:quote_source(first, last)
  local header = self:message_at(first, last)
  if header and header.label == "Codex" then
    return "Codex reply"
  elseif header and header.label == "You" then
    return "Your message"
  end
  return "Codex chat"
end

local function header(cwd)
  return "Codex   " .. vim.fn.fnamemodify(cwd, ":~"):gsub("%c", " ")
end

-- Restore in a single buffer edit. Re-parsing Markdown for every saved
-- message makes revisiting long manuscript conversations very expensive.
function View:restore(messages)
  local content = { header(self.cwd) }
  local marks = {}
  for _, message in ipairs(messages) do
    if message.tool then
      table.insert(content, "")
      message.row = #content
    else
      local label = message.label:gsub("%c", " ")
      local row = #content + 1
      vim.list_extend(content, { "", label, "" })
      vim.list_extend(content, lines(message.text))
      table.insert(marks, { row, label, message.turn, #content })
    end
  end
  table.insert(content, "")
  self.cursor, self.footer, self.current = nil, nil, nil
  self.headers = {}
  render.clear_images(self)
  api.nvim_buf_clear_namespace(self.buf, ns, 0, -1)
  api.nvim_buf_clear_namespace(self.buf, api.nvim_create_namespace("harneov.tool"), 0, -1)
  self:replace(0, -1, content)
  api.nvim_buf_set_extmark(self.buf, ns, 0, 0, { end_col = 5, hl_group = "Title" })
  for _, mark in ipairs(marks) do
    self:label(mark[1], mark[2], mark[3], mark[4])
  end
  for _, win in ipairs(vim.fn.win_findbuf(self.buf)) do
    api.nvim_win_set_cursor(win, { #content, 0 })
  end
  render.images(self, 1, #content, table.concat(content, "\n"))
end

function View:message(label, text, turn)
  self:finish()
  local start = api.nvim_buf_line_count(self.buf) - 1
  label = label:gsub("%c", " ")
  local content = { "", label, "" }
  vim.list_extend(content, lines(text))
  self:replace(start, start, content)
  self:label(start + 1, label, turn, start + #content)
  if label == "Image" then
    render.images(self, start + 3, start + #content, text)
  end
  return start + 3
end

function View:flush()
  local m = self.current
  if not m or #m.chunks == 0 then
    return
  end
  local delta = table.concat(m.chunks)
  m.chunks = {}
  local last = api.nvim_buf_line_count(self.buf) - 1
  local tail = api.nvim_buf_get_lines(self.buf, last - 1, last, true)[1]
  self:replace(last - 1, last, lines(tail .. delta))
  if api.nvim_get_current_buf() ~= self.buf then
    require("harneov.markdown").refresh(self.buf, false)
  end
end

function View:delta(id, text, turn)
  if not self.current or self.current.id ~= id then
    local first = self:message("Codex", "", turn)
    self.current = { id = id, first = first, chunks = {} }
    self:status("Writing…")
  end
  local m = self.current
  table.insert(m.chunks, text)
  if #m.chunks == 1 then
    vim.defer_fn(function()
      if self.current == m and api.nvim_buf_is_loaded(self.buf) then
        self:flush()
      end
    end, 55)
  end
end

-- A steer can land between two deltas of the same reply. Remember the
-- portion already printed above it, since completion includes the whole item.
function View:guidance(text, turn)
  if self.current then
    local id = self.current.id
    local previous = self.interrupted_reply
    local prefix = previous and previous.id == id and previous.prefix or ""
    self.interrupted_reply = { id = id, prefix = prefix .. self:finish() }
  end
  self:message("Guidance sent during turn", text, turn)
end

-- The completed item is authoritative. Some servers send only this event,
-- others stream a draft first. Never append the final answer twice.
function View:complete(id, text, turn)
  local previous = self.interrupted_reply
  if previous and previous.id == id then
    self.interrupted_reply = nil
    if vim.startswith(text, previous.prefix) then
      text = text:sub(#previous.prefix + 1)
      if text == "" and not self.current then
        return
      end
    end
  end
  if not self.current or self.current.id ~= id then
    self:delta(id, "", turn)
  end
  self:finish(text)
end

function View:finish(final)
  if not self.current then
    return
  end
  local first = self.current.first
  if not final then
    self:flush()
  end
  self.current = nil
  local last = api.nvim_buf_line_count(self.buf) - 1
  local visible = table.concat(api.nvim_buf_get_lines(self.buf, first, last, true), "\n")
  if final and final ~= visible then
    self:replace(first, last, lines(final))
  end
  render.images(self, first, api.nvim_buf_line_count(self.buf) - 1, final or visible)
  return final or visible
end

function View.new(cwd, opts)
  local buf = api.nvim_create_buf(true, true)
  local self =
    setmetatable({ buf = buf, cwd = cwd, opts = opts, images = {}, tools = {}, headers = {} }, View)
  self:set_title("New conversation")
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].undolevels = -1
  -- Reserve Snacks placements before FileType. Its automatic Markdown scanner
  -- would duplicate our previews and bypass render.resolve's local-file checks.
  vim.b[buf].snacks_image_attached = true
  vim.bo[buf].filetype = "harneov"
  vim.b[buf].harneov_cwd = cwd
  api.nvim_buf_set_lines(buf, 0, -1, false, { header(cwd), "" })
  api.nvim_buf_set_extmark(buf, ns, 0, 0, { end_col = 5, hl_group = "Title" })
  vim.bo[buf].modifiable = false
  return self
end

return View
