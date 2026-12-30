local api = vim.api
local context = require("harneov.context")
local M = {}

-- Neovim 0.13.0 can crash while measuring wrapped Markdown beside virtual
-- lines (neovim/neovim#43228). Level 1 keeps wrapping and replacement glyphs
-- without triggering the level 2 layout path. Keep lazy.lua in sync.
local version = vim.version()
M.conceallevel = version.major == 0 and version.minor == 13 and version.patch == 0 and 1 or 2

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

local function float(buf, input)
  local config = geometry(input)
  -- Keep the composer above the chat (55) and below Noice popupmenu (65).
  config.style, config.border, config.zindex = "minimal", "rounded", input and 60 or 55
  config.title = input and " Ask Codex " or " Codex "
  return api.nvim_open_win(buf, true, config)
end

local function owns(win, buf)
  return win and api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf
end

function M.visible(view)
  return owns(view.win, view.buf)
    and api.nvim_win_get_tabpage(view.win) == api.nvim_get_current_tabpage()
end

function M.resize(view)
  if view.layout == "float" and owns(view.win, view.buf) then
    api.nvim_win_set_config(view.win, geometry(false))
  end
  if owns(view.input, view.draft) then
    api.nvim_win_set_config(view.input, geometry(true))
  end
end

function M.remember(view, win)
  if not owns(win, view.buf) then
    return
  end
  view.cursor = api.nvim_win_get_cursor(win)
  if view.cursor[1] == api.nvim_buf_line_count(view.buf) then
    view.cursor = nil
  end
end

function M.hide(view)
  local win = view.win
  if not owns(win, view.buf) then
    return
  end
  M.remember(view, win)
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
    view.win = win
    view.previous = api.nvim_get_current_buf()
    api.nvim_win_set_buf(win, buf)
  elseif layout == "float" then
    win = float(buf, false)
  else
    local config = { split = layout == "vsplit" and "right" or "below" }
    if api.nvim_win_get_config(0).relative ~= "" then
      config.win = -1
    end
    win = api.nvim_open_win(buf, true, config)
  end
  if layout == "split" or layout == "vsplit" then
    view.last_split = layout
  end
  view.layout, view.win = layout, win
  M.configure(view, win)
  api.nvim_win_set_cursor(win, view.cursor or { api.nvim_buf_line_count(buf), 0 })
  view.cursor = nil
end

function M.configure(view, win)
  local wo = vim.wo[win][0]
  if view.winbar then
    wo.winbar = view.winbar
  end
  wo.number, wo.relativenumber, wo.signcolumn = vim.go.number, vim.go.relativenumber, "no"
  wo.wrap, wo.linebreak, wo.breakindent = true, true, true
  wo.foldenable, wo.spell, wo.cursorline = false, false, false
  wo.conceallevel, wo.concealcursor = M.conceallevel, "nc"
end

-- Use the same pane for a different chat, preserving the original source
-- buffer for q. A side conversation opens beside its parent.
function M.visit(view, from, beside)
  if owns(from.input, from.draft) then
    vim.cmd.stopinsert()
    api.nvim_win_close(from.input, true)
  end
  if vim.fn.win_findbuf(view.buf)[1] then
    return M.show(view)
  end
  local win = from.win
  if not owns(win, from.buf) then
    return M.show(view)
  end
  api.nvim_set_current_win(win)
  if beside and api.nvim_win_get_config(win).relative == "" then
    local layout = api.nvim_win_get_width(win) >= 90 and "vsplit" or "split"
    if pcall(M.show, view, layout) then
      return
    end
  end
  M.remember(from, win)
  view.previous, view.layout = from.previous, from.layout
  from.win = nil
  view.win = win
  api.nvim_win_set_buf(win, view.buf)
  M.configure(view, win)
  api.nvim_win_set_cursor(win, view.cursor or { api.nvim_buf_line_count(view.buf), 0 })
  view.cursor = nil
end

function M.compose(session, revise)
  if session.switching or session.cli then
    return vim.notify("Wait for the conversation to load.", vim.log.levels.WARN)
  end
  local view = session.view
  view.draft_revise = revise == true
  if owns(view.input, view.draft) then
    context.update(session)
    api.nvim_set_current_win(view.input)
    vim.cmd.startinsert({ bang = true })
    return
  end
  if not view.draft or not api.nvim_buf_is_valid(view.draft) then
    local buf = api.nvim_create_buf(false, true)
    view.draft = buf
    vim.bo[buf].bufhidden = "hide"
    vim.bo[buf].filetype = "harneov_input"
    vim.b[buf].harneov_cwd = session.cwd
    vim.b[buf].harneov_buffer = view.buf
    require("harneov.completion").setup(buf, session.cwd)
    local function close()
      vim.cmd.stopinsert()
      if owns(view.input, buf) then
        api.nvim_win_close(view.input, true)
      end
    end
    local function submit(steer)
      local prompt = table.concat(api.nvim_buf_get_lines(buf, 0, -1, true), "\n")
      return require("harneov.commands").submit(session, prompt, view.draft_revise, function()
        view.draft_revise = false
        api.nvim_buf_set_lines(buf, 0, -1, true, { "" })
        close()
      end, steer)
    end
    for key, action in pairs({
      ["<C-f>"] = "attach",
      ["<C-p>"] = "menu",
      ["<C-b>"] = "buffers",
      ["<C-g>"] = "context",
    }) do
      vim.keymap.set({ "i", "n" }, key, function()
        if action == "menu" and vim.fn.pumvisible() == 1 then
          api.nvim_feedkeys(vim.keycode("<C-p>"), "in", false)
          return
        end
        if action == "menu" then
          close()
        end
        require("harneov.commands").run(session, action)
      end, { buffer = buf, desc = "Codex " .. action })
    end
    for _, key in ipairs({ "<C-t>", "<C-CR>" }) do
      vim.keymap.set({ "i", "n" }, key, function()
        submit(true)
      end, { buffer = buf, desc = "Send or steer Codex" })
    end
    vim.keymap.set({ "i", "n" }, "<C-s>", submit, { buffer = buf, desc = "Send or queue for Codex" })
    vim.keymap.set("n", "<CR>", submit, { buffer = buf, desc = "Send to Codex" })
    vim.keymap.set("n", "q", close, { buffer = buf, desc = "Keep draft" })
  end
  view.input = float(view.draft, true)
  context.update(session)
  vim.wo[view.input].wrap = true
  vim.wo[view.input].linebreak = true
  vim.cmd.startinsert({ bang = true })
end

return M
