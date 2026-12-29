local api = vim.api
local context = require("harneov.context")
local ui = require("harneov.ui")
local M = {}

local function refresh(s)
  s.view:status(s.view.state)
end

function M.pause(s)
  if #s.queue > 0 then
    s.queue.paused = true
    refresh(s)
  end
end

function M.advance(s)
  local q = s.queue
  if #q == 0 or s.busy or q.paused or q.sending or s.client.closed or s.cli or s.switching then
    return
  end
  if s.questions then
    return M.pause(s)
  end
  s:dispatch(table.remove(q, 1))
end

-- Keep a rejected steer available for retry without overwriting a newer draft.
function M.steer(s, text, clear)
  local input, labels, quotes = context.build(s, text, text)
  if not input then
    return ui.warn(labels)
  end
  local entry =
    { text = text, input = input, labels = labels, quotes = quotes, attachments = s.attachments }
  local sent = s:steer(text, function(err)
    if err then
      table.insert(s.queue, 1, entry)
      M.pause(s)
    end
  end, input)
  if sent then
    s.attachments = {}
    context.update(s)
    if clear then
      clear()
    end
  end
end

local function edit(s, entry)
  local panel = ui.panel(s, "Edit queued prompt", entry.text, {
    height = 8,
    footer = "Ctrl-S save · Esc cancel",
  })
  s.panel = panel
  vim.bo[panel.buf].modifiable = true
  vim.keymap.set({ "i", "n" }, "<C-s>", function()
    local text = table.concat(api.nvim_buf_get_lines(panel.buf, 0, -1, false), "\n")
    if not text:find("%S") then
      return ui.warn("Enter a prompt.")
    end
    local input, labels, quotes =
      context.build({ cwd = s.cwd, attachments = entry.attachments }, text, text)
    if not input then
      return ui.warn(labels)
    end
    entry.text, entry.input, entry.labels, entry.quotes = text, input, labels, quotes
    vim.cmd.stopinsert()
    panel.close()
    refresh(s)
    M.open(s)
  end, { buffer = panel.buf })
  vim.keymap.set("i", "<Esc>", function()
    vim.cmd.stopinsert()
    panel.close()
  end, { buffer = panel.buf })
  vim.cmd.startinsert({ bang = true })
end

function M.open(s)
  local q = s.queue
  if #q == 0 then
    return ui.warn("No queued prompts.")
  end
  if q.sending then
    return ui.warn("Waiting for steering confirmation.")
  end
  if s.panel then
    s.panel.close()
  end
  local rows = {}
  for i, entry in ipairs(q) do
    rows[i] = ("%d. %s"):format(i, ui.single(entry.text))
  end
  local panel = ui.panel(s, "Queued prompts", rows, {
    select = true,
    height = #rows + 2,
    footer = "e edit · d remove · s steer · r resume · q close",
  })
  s.panel = panel
  local entries = vim.list_slice(q)
  local function selected(action)
    return function()
      local entry = entries[api.nvim_win_get_cursor(panel.win)[1]]
      panel.close()
      for i, current in ipairs(q) do
        if current == entry then
          return action(entry, i)
        end
      end
      ui.warn("That prompt has already started.")
    end
  end
  panel.key(
    "d",
    selected(function(_, i)
      table.remove(q, i)
      if #q == 0 then
        q.paused = nil
      end
      refresh(s)
      if #q > 0 then
        M.open(s)
      end
    end)
  )
  panel.key(
    "e",
    selected(function(entry)
      M.pause(s)
      edit(s, entry)
    end)
  )
  panel.key(
    "s",
    selected(function(entry)
      q.sending = s:steer(entry.text, function(err)
        q.sending = nil
        if err then
          return M.pause(s)
        end
        for i, current in ipairs(q) do
          if current == entry then
            table.remove(q, i)
            break
          end
        end
        if #q == 0 then
          q.paused = nil
        end
        refresh(s)
        M.advance(s)
      end, entry.input)
    end)
  )
  panel.key("r", function()
    panel.close()
    if s.questions then
      return ui.warn("Answer the pending questions first.")
    end
    q.paused = nil
    refresh(s)
    M.advance(s)
  end)
end

return M
