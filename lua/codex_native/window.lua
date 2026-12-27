local api = vim.api
local M = {}

local function geometry(input)
  local cols, rows = vim.o.columns, vim.o.lines - vim.o.cmdheight
  local w = math.max(1, math.min(cols - 4, input and 86 or 116, math.floor(cols * 0.86)))
  local h = math.max(1, math.min(rows - 4, input and 7 or math.floor(rows * 0.8)))
  return {
    relative = "editor",
    width = w,
    height = h,
    col = math.floor((cols - w - 2) / 2),
    row = math.max(0, input and rows - h - 3 or math.floor((rows - h - 2) / 2)),
  }
end

local function float(buf, input, title)
  local config = geometry(input)
  config.style, config.border, config.zindex = "minimal", "rounded", input and 65 or 55
  config.title = title or " Codex "
  if input and config.width > 49 then
    config.footer = " Ctrl-S send · Esc normal · q keep draft "
  end
  return api.nvim_open_win(buf, true, config)
end

local function owns(win, buf)
  return win and api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf
end

function M.resize(view)
  if view.layout == "float" and owns(view.win, view.buf) then
    api.nvim_win_set_config(view.win, geometry(false))
  end
  if owns(view.input, view.draft) then
    api.nvim_win_set_config(view.input, geometry(true))
  end
end

function M.hide(view)
  local win = view.win
  if not owns(win, view.buf) then
    return
  end
  view.cursor = api.nvim_win_get_cursor(win)
  if view.cursor[1] == api.nvim_buf_line_count(view.buf) then
    view.cursor = nil
  end
  if view.layout == "buffer" and view.previous and api.nvim_buf_is_valid(view.previous) then
    api.nvim_win_set_buf(win, view.previous)
  elseif not pcall(api.nvim_win_hide, win) then
    api.nvim_win_set_buf(win, api.nvim_create_buf(true, false))
  end
  view.win = nil
end

function M.show(view, layout)
  local buf = view.buf
  if not owns(view.win, buf) then
    view.win = vim.fn.win_findbuf(buf)[1]
    if view.win then
      view.layout = "buffer"
    end
    view.previous = nil
  end
  if view.win then
    if not layout or layout == view.layout then
      api.nvim_set_current_win(view.win)
      return
    end
    M.hide(view)
  end
  layout = layout or view.layout or view.opts.layout
  local win
  if layout == "buffer" then
    win = api.nvim_get_current_win()
    view.previous = api.nvim_get_current_buf()
    api.nvim_win_set_buf(win, buf)
  elseif layout == "float" then
    win = float(buf, false)
  else
    win = api.nvim_open_win(buf, true, { split = layout == "vsplit" and "right" or "below" })
  end
  view.layout, view.win = layout, win
  local wo = vim.wo[win][0]
  if view.winbar then
    wo.winbar = view.winbar
  end
  wo.number, wo.relativenumber, wo.signcolumn = false, false, "no"
  wo.wrap, wo.linebreak, wo.breakindent = true, true, true
  wo.foldenable, wo.spell, wo.cursorline = false, false, false
  wo.conceallevel, wo.concealcursor = 2, "nc"
  api.nvim_win_set_cursor(win, view.cursor or { api.nvim_buf_line_count(buf), 0 })
  view.cursor = nil
end

function M.compose(session, revise)
  if session.switching or session.cli then
    return vim.notify("Wait for the conversation to load.", vim.log.levels.WARN)
  end
  local view = session.view
  if revise ~= nil then
    view.draft_revise = revise
  end
  view.draft_revise = view.passage and view.draft_revise or false
  local title = view.draft_revise and " Revise " or " Ask Codex "
  if view.passage then
    title = title .. "· " .. view.passage.label .. " "
  end
  if owns(view.input, view.draft) then
    api.nvim_win_set_config(view.input, { title = title })
    api.nvim_set_current_win(view.input)
    return
  end
  if not view.draft or not api.nvim_buf_is_valid(view.draft) then
    local buf = api.nvim_create_buf(false, true)
    view.draft = buf
    vim.bo[buf].bufhidden = "hide"
    vim.bo[buf].filetype = "codex_input"
    vim.b[buf].codex_cwd = session.cwd
    local function close()
      vim.cmd.stopinsert()
      if owns(view.input, buf) then
        api.nvim_win_close(view.input, true)
      end
    end
    local function submit()
      local prompt = table.concat(api.nvim_buf_get_lines(buf, 0, -1, true), "\n")
      return require("codex_native.commands").submit(session, prompt, view.draft_revise, function()
        view.draft_revise = false
        api.nvim_buf_set_lines(buf, 0, -1, true, { "" })
        close()
      end)
    end
    for key, action in pairs({ ["<C-f>"] = "attach", ["<C-p>"] = "menu", ["<C-b>"] = "buffers" }) do
      vim.keymap.set({ "i", "n" }, key, function()
        if action == "menu" then
          close()
        end
        require("codex_native.commands").run(session, action)
      end, { buffer = buf, desc = "Codex " .. action })
    end
    vim.keymap.set({ "i", "n" }, "<C-s>", submit, { buffer = buf, desc = "Send to Codex" })
    vim.keymap.set("n", "<CR>", submit, { buffer = buf, desc = "Send to Codex" })
    vim.keymap.set("n", "q", close, { buffer = buf, desc = "Keep draft" })
  end
  view.input = float(view.draft, true, title)
  require("codex_native.context").update(session)
  vim.wo[view.input].wrap = true
  vim.wo[view.input].linebreak = true
  vim.cmd.startinsert({ bang = true })
end

return M
