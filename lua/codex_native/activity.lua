local api = vim.api
local ui = require("codex_native.ui")
local M = {}
local icons =
  { completed = "✓", failed = "✗", declined = "×", inProgress = "●", interrupted = "■" }
local function inspect(value)
  if value == nil then
    return ""
  end
  if type(value) == "string" then
    return value
  end
  return vim.inspect(value)
end

local function truncate(text)
  if #text <= 65536 then
    return text
  end
  return "… earlier output omitted …\n" .. text:sub(-65536):gsub("^[\128-\191]+", "")
end

local function record(item)
  if not item.id then
    return
  end
  local kind = item.type
  local title, body, path, syntax
  if kind == "commandExecution" then
    title = "$ " .. (item.command or "command")
    body = item.aggregatedOutput
  elseif kind == "fileChange" then
    local names, parts = {}, {}
    for _, c in ipairs(item.changes or {}) do
      local name = c.kind.move_path or c.path
      path = path or name
      table.insert(names, name)
      table.insert(parts, "--- " .. c.path .. "\n+++ " .. name .. "\n" .. c.diff)
    end
    title = "Edit  " .. table.concat(names, ", ")
    body = table.concat(parts, "\n")
    syntax = "diff"
  elseif kind == "mcpToolCall" then
    title = "MCP  " .. item.server .. " / " .. item.tool
    body = inspect(item.arguments) .. "\n" .. inspect(item.error or item.result)
  elseif kind == "dynamicToolCall" then
    title = "Tool  " .. item.tool
    body = inspect(item.contentItems)
  elseif kind == "webSearch" then
    title = "Search  " .. (item.query or "")
    body = inspect(item.action)
  elseif kind == "imageView" then
    path = item.path
    title = "View  " .. path
  elseif kind == "collabAgentToolCall" then
    title = "Agent  " .. item.tool .. "  " .. table.concat(item.receiverThreadIds or {}, ", ")
    body = (item.prompt or "") .. "\n" .. inspect(item.agentsStates)
  elseif kind == "subAgentActivity" then
    title = "Agent  " .. item.agentPath .. "  " .. item.kind
    body = item.agentThreadId
  elseif kind == "reasoning" and item.summary and #item.summary > 0 then
    -- Only server-provided public summaries belong in the UI.
    title = "Summary"
    body = table.concat(item.summary, "\n")
  else
    return
  end
  return {
    id = item.id,
    title = ui.single(title),
    status = item.status or "completed",
    body = body and truncate(body),
    path = path,
    syntax = syntax,
    exit = item.exitCode,
    duration = item.durationMs,
  }
end
M.record = record

function M.line(rec)
  local suffix = rec.exit and ("  [exit " .. rec.exit .. "]") or ""
  if rec.duration then
    suffix = suffix .. ("  %.2fs"):format(rec.duration / 1000)
  end
  return (icons[rec.status] or "·") .. "  " .. rec.title .. suffix
end

function M.reset(s)
  if s.panel then
    s.panel.close()
  end
  s.panel = nil
  s.logs, s.order, s.changes, s.agents, s.plan = {}, {}, {}, {}, {}
  s.diff, s.explanation = nil, nil
  s.view.tools = {}
end

local function agent(s, item)
  if item.type == "subAgentActivity" then
    local id = item.agentThreadId
    local a = s.agents[id] or {}
    a.path, a.status, a.model = item.agentPath, item.kind, item.model or a.model
    s.agents[id] = a
  elseif item.type == "collabAgentToolCall" then
    for _, id in ipairs(item.receiverThreadIds or {}) do
      local state = (item.agentsStates or {})[id] or {}
      local a = s.agents[id] or {}
      a.status = state.status or a.status or item.status
      a.text = state.message or item.prompt or a.text
      a.model = item.model or a.model
      s.agents[id] = a
    end
  end
end

local function refresh(s)
  if s.panel and s.panel.valid() and s.panel.refresh and not s.refreshing then
    s.refreshing = true
    vim.defer_fn(function()
      s.refreshing = false
      if s.panel and s.panel.valid() and s.panel.refresh then
        s.panel.refresh()
      end
    end, 80)
  end
end

function M.paint(s, rec)
  local view = s.view
  if not rec or (view.current and not rec.row) then
    return
  end
  if not rec.row then
    local start = api.nvim_buf_line_count(view.buf) - 1
    view:replace(start, start, { "" })
    rec.row = start + 1
    view.tools[rec.row] = rec
  end
  rec.mark =
    api.nvim_buf_set_extmark(view.buf, api.nvim_create_namespace("codex_native.tool"), rec.row - 1, 0, {
      id = rec.mark,
      virt_text = {
        { "▸ ", "Identifier" },
        { M.line(rec), rec.status == "failed" and "DiagnosticError" or "Comment" },
      },
      virt_text_pos = "overlay",
      right_gravity = false,
    })
end

local function register(s, item, completed)
  agent(s, item)
  local nextrec = record(item)
  if not nextrec then
    return
  end
  local rec = s.logs[item.id]
  if not rec then
    rec = {}
    table.insert(s.order, rec)
    s.logs[item.id] = rec
  end
  for k, v in pairs(nextrec) do
    rec[k] = v
  end
  if not completed then
    rec.status = "inProgress"
  end
  if item.type == "fileChange" and completed and rec.status == "completed" then
    for _, c in ipairs(item.changes or {}) do
      s.changes[c.kind.move_path or c.path] = c.kind.type
    end
  end
  return rec
end

function M.restore(s, messages)
  for _, msg in ipairs(messages) do
    if msg.tool then
      local rec = register(s, msg.tool, true)
      if rec then
        rec.row = msg.row
        s.view.tools[rec.row] = rec
        M.paint(s, rec)
      end
    end
  end
end

function M.event(s, method, p)
  local rec = s.logs[p.itemId]
  if method == "item/started" or method == "item/completed" then
    if p.item.type == "fileChange" and method == "item/completed" and p.item.status == "completed" then
      require("codex_native.editor").refresh(s, p.item.changes)
    end
    rec = register(s, p.item, method == "item/completed")
    if not rec then
      return
    end
    M.paint(s, rec)
  elseif method == "turn/plan/updated" then
    s.plan, s.explanation = p.plan, p.explanation
    local n = 0
    for _, step in ipairs(p.plan) do
      if step.status == "completed" then
        n = n + 1
      end
    end
    s.view:status(("Plan %d/%d · p steps"):format(n, #p.plan))
  elseif method == "turn/diff/updated" then
    s.diff = p.diff
  elseif method == "item/fileChange/patchUpdated" and s.items[p.itemId] then
    local item = s.items[p.itemId]
    item.changes = p.changes
    M.paint(s, register(s, item, false))
  elseif
    rec
    and (
      method == "item/commandExecution/outputDelta"
      or method == "item/fileChange/outputDelta"
      or method == "item/mcpToolCall/progress"
    )
  then
    rec.body = truncate((rec.body or "") .. (p.delta or p.message or ""))
  else
    return
  end
  refresh(s)
end

function M.finish(s)
  for _, rec in ipairs(s.order) do
    if rec.status == "inProgress" then
      rec.status = "interrupted"
    end
    if not rec.row or rec.status == "interrupted" then
      M.paint(s, rec)
    end
  end
  refresh(s)
end

local function panel(s, title, build, opts)
  if s.panel then
    s.panel.close()
  end
  local p = ui.panel(s, title, build(), opts)
  p.refresh = function()
    p.update(build())
  end
  s.panel = p
  return p
end

function M.detail(s, rec)
  local p = panel(s, "Activity", function()
    return M.line(rec) .. "\n\n" .. (rec.body or "No output yet.")
  end, { syntax = rec.syntax, footer = "Backspace list · gf file · q close" })
  p.key("<BS>", function()
    M.show(s, "tools")
  end)
  if rec.path then
    p.key("gf", function()
      require("codex_native.editor").jump(s, rec.path)
    end)
  end
end

function M.show(s, kind)
  if kind == "diff" then
    local p = panel(s, "Latest turn · diff", function()
      if s.diff and s.diff ~= "" then
        return s.diff
      end
      local patches = {}
      for i = s.turn_start or 1, #s.order do
        local rec = s.order[i]
        if rec.syntax == "diff" then
          table.insert(patches, rec.body or "")
        end
      end
      return #patches > 0 and table.concat(patches, "\n") or "No patch reported for this turn."
    end, { syntax = "diff", wrap = false, footer = "Enter open file · q close" })
    p.key("<CR>", function()
      for i = api.nvim_win_get_cursor(0)[1], 1, -1 do
        local path = api.nvim_buf_get_lines(p.buf, i - 1, i, false)[1]:match("^%+%+%+ (.+)$")
        if path then
          return require("codex_native.editor").jump(s, (path:gsub("^b/", "")))
        end
      end
    end)
    return
  end
  if kind == "steps" then
    return panel(s, "Plan", function()
      local rows = { ui.single(s.explanation or "Current turn"), "" }
      for _, step in ipairs(s.plan) do
        local tag = ({ completed = "✓", inProgress = "●", pending = "○" })[step.status] or "·"
        table.insert(rows, tag .. "  " .. ui.single(step.step))
      end
      if #s.plan == 0 then
        table.insert(rows, "No checklist reported yet.")
      end
      return rows
    end)
  end
  if kind == "agents" then
    local ids
    local p = panel(s, "Agents", function()
      ids = vim.tbl_keys(s.agents)
      table.sort(ids)
      local rows = {}
      for _, id in ipairs(ids) do
        local a = s.agents[id]
        table.insert(
          rows,
          ui.single(("%s  %s  %s  %s"):format(a.status, a.path or id, a.model or "", a.text or ""))
        )
      end
      return #rows > 0 and rows or { "No agents reported." }
    end, { select = true, footer = "Enter inspect · q close" })
    p.key("<CR>", function()
      local id = ids[api.nvim_win_get_cursor(0)[1]]
      if not id then
        return
      end
      local a = s.agents[id]
      local detail = panel(s, "Agent · " .. (a.path or id), function()
        return id .. "\n" .. (a.status or "") .. "\n\n" .. (a.text or "")
      end, { footer = "r read conversation · Backspace agents · q close" })
      detail.key("r", function()
        ui.request(s, "thread/read", { threadId = id, includeTurns = true }, function(result)
          if not detail.valid() then
            return
          end
          require("codex_native.history").load(s.client, result.thread, function(messages, err)
            if not detail.valid() then
              return
            end
            if err then
              return ui.warn(err)
            end
            local lines = {}
            for _, msg in ipairs(messages) do
              if not msg.tool then
                table.insert(lines, msg.label .. "\n" .. msg.text)
              end
            end
            if #lines == 0 then
              return ui.warn("No saved messages for this agent.")
            end
            local child = panel(s, "Agent history", function()
              return table.concat(lines, "\n\n")
            end, { syntax = "markdown", footer = "Backspace agents · q close" })
            child.key("<BS>", function()
              M.show(s, "agents")
            end)
          end)
        end)
      end)
      detail.key("<BS>", function()
        M.show(s, "agents")
      end)
    end)
    return
  end
  local p = panel(s, "Activity", function()
    local rows = {}
    for _, rec in ipairs(s.order) do
      table.insert(rows, M.line(rec))
    end
    return #rows > 0 and rows or { "No tool calls yet." }
  end, { select = true, follow = true, footer = "Enter inspect · q close" })
  p.key("<CR>", function()
    local rec = s.order[api.nvim_win_get_cursor(0)[1]]
    if rec then
      M.detail(s, rec)
    end
  end)
end
return M
