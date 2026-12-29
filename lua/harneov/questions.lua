-- Codex delivers asynchronous questions on completed agent messages.
local api = vim.api
local ui = require("harneov.ui")
local ns = api.nvim_create_namespace("harneov_questions")
local M = {}

local function title(s)
  local state = s.questions
  return (" Codex · Question %d/%d%s "):format(
    #state.answers + 1,
    #state.list,
    s.busy and "" or " · Follow-up"
  )
end

function M.refresh(s)
  local panel = s.questions and s.questions.panel
  if panel and panel.valid() then
    api.nvim_win_set_config(panel.win, { title = title(s) })
  end
end

function M.clear(s)
  local state = s.questions
  if not state then
    return
  end
  s.questions = nil
  if state.panel then
    state.panel.close()
  end
  if not s.client.closed and api.nvim_buf_is_loaded(s.view.buf) then
    s:update_bar()
  end
end

local function send(s, state)
  local text = table.concat(state.answers, "\n")
  if not s.busy then
    -- A late answer is literal text. Never expand @mentions or consume the
    -- user's queued context, draft or passage as part of this follow-up.
    s.view:message("You", text)
    return s:submit({ { type = "text", text = text, text_elements = {} } })
  end
  state.sending = true
  s:steer(text, function(err)
    if s.questions ~= state then
      return
    end
    state.sending = false
    if err then
      table.remove(state.answers)
    elseif #state.answers == #state.list then
      M.clear(s)
    else
      -- Another question arrived while the server acknowledged this batch.
      state.list = vim.list_slice(state.list, #state.answers + 1)
      state.answers = {}
    end
  end)
end

local function show(s, state, custom)
  local index = #state.answers + 1
  local question = state.list[index]
  local prompt = ui.single(question.title)
  local options = question.options or {}
  local input = custom or #options == 0
  local rows = { "" }
  if not input then
    rows[1] = prompt
    for i, option in ipairs(options) do
      rows[i + 1] = ("  %d. %s"):format(i, ui.single(option))
    end
    table.insert(rows, "  Other…")
  end
  local panel = ui.panel(s, title(s), rows, {
    width = 76,
    height = #rows + 3,
    select = not input,
    footer = input and "Enter confirm · Esc later" or "j/k choose · Enter select · Esc later",
  })
  state.panel = panel
  local function answer(value)
    if s.questions ~= state or not panel.valid() or s.cli or s.switching or not value:find("%S") then
      return
    end
    vim.cmd.stopinsert()
    panel.close()
    table.insert(state.answers, prompt .. " " .. value)
    if index < #state.list then
      show(s, state)
    else
      send(s, state)
    end
  end
  if input then
    vim.bo[panel.buf].modifiable = true
    api.nvim_buf_set_extmark(panel.buf, ns, 0, 0, {
      virt_text = { { prompt .. "  ", "Title" } },
      virt_text_pos = "inline",
      right_gravity = false,
    })
    vim.keymap.set({ "n", "i" }, "<CR>", function()
      answer(table.concat(api.nvim_buf_get_lines(panel.buf, 0, -1, false), "\n"))
    end, { buffer = panel.buf })
    vim.keymap.set("i", "<Esc>", function()
      vim.cmd.stopinsert()
      panel.close()
    end, { buffer = panel.buf })
    vim.cmd.startinsert()
  else
    api.nvim_win_set_cursor(panel.win, { 2, 0 })
    panel.key("<CR>", function()
      local choice = api.nvim_win_get_cursor(panel.win)[1] - 1
      if options[choice] then
        answer(options[choice])
      elseif choice > #options then
        panel.close()
        show(s, state, true)
      end
    end)
  end
end

function M.open(s)
  local state = s.questions
  if not state then
    return ui.warn("No pending Codex questions.")
  end
  if state.sending or (s.busy and not s.turn) then
    return ui.warn("Waiting for Codex.")
  end
  if state.panel and state.panel.valid() then
    return api.nvim_set_current_win(state.panel.win)
  end
  show(s, state)
end

function M.receive(s, item)
  local first = not s.questions
  s.questions = s.questions or { list = {}, answers = {} }
  vim.list_extend(s.questions.list, item.questions)
  s:update_bar()
  M.refresh(s)
  if first then
    if api.nvim_get_current_buf() == s.view.buf and api.nvim_get_mode().mode == "n" then
      M.open(s)
    else
      vim.notify(("Codex #%d · Question pending · press a in chat"):format(s.view.buf))
    end
  end
end

return M
