local api = vim.api
local M = {}
function M.warn(msg)
  vim.notify(msg, vim.log.levels.WARN, { title = "Harneov" })
end
function M.single(text)
  return vim.trim((text or ""):gsub("[%s%c]+", " "))
end

function M.pick(title, choices, callback, cancel)
  if #choices == 0 then
    return M.warn("No options available for " .. title)
  end
  local ok, snacks = pcall(require, "snacks")
  local select_item = ok and snacks.picker.select or vim.ui.select
  select_item(choices, {
    prompt = title,
    format_item = function(c)
      return c.label
    end,
    snacks = { layout = { layout = { zindex = 90 } } },
  }, function(choice)
    if choice then
      callback(choice)
    elseif cancel then
      cancel()
    end
  end)
end

-- Results from an old thread or a disposed chat must not mutate its successor.
function M.scoped(s, callback)
  local thread = s.thread
  return function(...)
    if not s.client.closed and not s.switching and (not thread or s.thread == thread) then
      return callback(...)
    end
  end
end

function M.request(s, method, params, cb)
  s.client:request(
    method,
    params,
    M.scoped(s, function(result, err)
      if err then
        return M.warn(method .. " · " .. err)
      end
      cb(result or {})
    end)
  )
end

function M.panel(s, title, lines, opts)
  opts = opts or {}
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].undolevels = -1
  vim.b[buf].harneov_cwd = s.cwd
  vim.b[buf].harneov_buffer = s.view.buf
  local width = math.max(1, math.min(vim.o.columns - 4, opts.width or 116))
  local height =
    math.max(1, math.min(vim.o.lines - 5, opts.height or math.max(8, math.floor(vim.o.lines * 0.72))))
  local win = api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(0, math.floor((vim.o.lines - height - 3) / 2)),
    col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
    border = "rounded",
    style = "minimal",
    zindex = 75,
    title = " " .. M.single(title) .. " ",
    footer = " " .. (opts.footer or "q close") .. " ",
  })
  local panel = { buf = buf, win = win }
  function panel.valid()
    return api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf
  end
  function panel.close()
    if panel.valid() then
      api.nvim_win_close(win, true)
    end
  end
  function panel.update(content)
    if not panel.valid() then
      return
    end
    local cursor = api.nvim_win_get_cursor(win)
    local follow = opts.follow and cursor[1] == api.nvim_buf_line_count(buf)
    local rows = vim.split(
      type(content) == "string" and content or table.concat(content, "\n"),
      "\n",
      { plain = true }
    )
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, rows)
    vim.bo[buf].modifiable = false
    api.nvim_win_set_cursor(win, { follow and #rows or math.min(cursor[1], math.max(#rows, 1)), 0 })
  end
  function panel.key(key, fn)
    vim.keymap.set("n", key, fn, { buffer = buf, nowait = true, silent = true })
  end
  panel.update(lines)
  vim.wo[win].wrap = opts.wrap ~= false
  vim.wo[win].linebreak = true
  vim.wo[win].cursorline = opts.select == true
  if opts.syntax then
    vim.bo[buf].syntax = opts.syntax
  end
  panel.key("q", panel.close)
  panel.key("<Esc>", panel.close)
  return panel
end
return M
