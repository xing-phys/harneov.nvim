local ui = require("harneov.ui")
local controls = require("harneov.controls")
local catalog = require("harneov.catalog")
local context = require("harneov.context")
local activity = require("harneov.activity")
local M = {}

local function panel(s, title, lines)
  if s.panel then
    s.panel.close()
  end
  s.panel = ui.panel(s, title, lines)
end

local function status(s)
  local rows = {
    ui.single(s.name or "Conversation"),
    s.thread,
    s.cwd,
    "",
    "Model       " .. (s.model or "default") .. " · " .. (s.effort or "auto"),
    "Mode        " .. (s.mode or "default"),
    "Policy      " .. (s:readonly() and "read-only" or s.policy or "configured"),
    "Sandbox     "
      .. (s:readonly() and "readOnly" or (s.initial_policy.sandboxPolicy or {}).type or "configured"),
    "Approvals   " .. (s:readonly() and "never" or s.policy == "ask" and "untrusted" or type(
      s.initial_policy.approvalPolicy
    ) == "string" and s.initial_policy.approvalPolicy or "configured"),
    "Session     " .. s.view.state,
  }
  if s.owner then
    table.insert(rows, "Side chat of " .. s.owner)
  elseif s.parent then
    table.insert(rows, "Forked from " .. s.parent)
  end
  local usage = s.usage
  if usage then
    table.insert(rows, "")
    table.insert(rows, "Tokens              Latest       Total")
    for _, f in ipairs({
      { "Input", "inputTokens" },
      { "Cached input", "cachedInputTokens" },
      { "Output", "outputTokens" },
      { "Reasoning", "reasoningOutputTokens" },
      { "Total", "totalTokens" },
    }) do
      table.insert(
        rows,
        ("%-17s %8d    %8d"):format(f[1], usage.last[f[2]] or 0, usage.total[f[2]] or 0)
      )
    end
    if usage.modelContextWindow then
      table.insert(rows, "Context window    " .. usage.modelContextWindow)
    end
  else
    table.insert(rows, "Waiting for token usage from Codex.")
  end
  panel(s, "Status", rows)
end

local function limits(s)
  ui.request(s, "account/rateLimits/read", vim.empty_dict(), function(result)
    local rows = {}
    local entries = result.rateLimitsByLimitId
    if not entries or not next(entries) then
      entries = { codex = result.rateLimits }
    end
    for _, id in ipairs(vim.fn.sort(vim.tbl_keys(entries))) do
      local limit = entries[id]
      table.insert(rows, limit.limitName or id)
      for _, which in ipairs({ "primary", "secondary" }) do
        local rate = limit[which]
        if rate then
          local duration = rate.windowDurationMins and rate.windowDurationMins .. " min" or which
          local reset = rate.resetsAt and os.date(" · resets %Y-%m-%d %H:%M", rate.resetsAt) or ""
          table.insert(rows, ("  %s  ·  %s%% used%s"):format(duration, rate.usedPercent, reset))
        end
      end
    end
    panel(s, "Account limits", #rows > 0 and rows or { "No limits reported." })
  end)
end

local function skills(s)
  ui.request(s, "skills/list", { cwds = { s.cwd } }, function(result)
    local choices = {}
    for _, group in ipairs(result.data) do
      for _, skill in ipairs(group.skills or {}) do
        if skill.enabled ~= false then
          local desc = (skill.interface or {}).shortDescription or skill.description
          table.insert(choices, { label = "$" .. skill.name .. "  " .. ui.single(desc), skill = skill })
        end
      end
    end
    ui.pick(
      "Invoke with next prompt",
      choices,
      ui.scoped(s, function(c)
        local skill = c.skill
        context.add(
          s,
          { label = "$" .. skill.name, input = { type = "skill", name = skill.name, path = skill.path } }
        )
      end)
    )
  end)
end

local function mcp(s)
  local rows = {}
  local function page(cursor)
    ui.request(
      s,
      "mcpServerStatus/list",
      { cursor = cursor, limit = 50, threadId = s.thread },
      function(result)
        for _, server in ipairs(result.data) do
          table.insert(rows, server.name .. " · " .. server.authStatus)
          for _, name in ipairs(vim.fn.sort(vim.tbl_keys(server.tools or {}))) do
            table.insert(
              rows,
              "  " .. name .. "  " .. ui.single(server.tools[name].description):sub(1, 180)
            )
          end
          table.insert(rows, "")
        end
        if result.nextCursor then
          return page(result.nextCursor)
        end
        panel(s, "MCP servers and tools", #rows > 0 and rows or { "No servers reported." })
      end
    )
  end
  page()
end

local function permission(s, arg)
  local choices = {
    { id = "default", label = "Configured defaults · restore original sandbox and approvals" },
    { id = "read", label = "Read only · no writes, network or escalations" },
    { id = "ask", label = "Ask for untrusted commands · keep the original sandbox" },
  }
  local function set(option)
    if s.busy then
      return ui.warn("Wait for the current turn.")
    end
    s.policy = option.id
    if s.policy == "default" then
      s.policy = nil
    end
    s:update_bar()
  end
  if arg == "" then
    return ui.pick("Permissions · next prompts", choices, ui.scoped(s, set))
  end
  for _, option in ipairs(choices) do
    if option.id == arg then
      return set(option)
    end
  end
  ui.warn("Use /permissions default, read or ask.")
end

local function branch(s, spec)
  if spec.side and s.history_mode ~= "paginated" then
    return ui.warn(
      "Codex requires paginated history for attached chats. This older session supports /fork."
    )
  end
  if s.busy and not spec.last_turn then
    if not s.turn then
      return ui.warn("Wait for the turn to start or select an earlier reply.")
    end
    spec.before_turn = s.turn
  end
  spec.fork = true
  return require("harneov").navigate(s, { id = s.thread, historyMode = s.history_mode }, spec)
end

function M.from_reply(s, action, quote, prompt)
  if not s.thread or s.cli or s.switching or s.client.closed then
    return ui.warn("Wait for a connected conversation.")
  end
  local first = quote and quote.row or vim.api.nvim_win_get_cursor(0)[1] - 1
  local message
  if not quote or quote.buf == s.view.buf then
    message = s.view:message_at(first, quote and quote.stop)
  end
  if not message or message.label ~= "Codex" or not message.turn or message.turn == s.turn then
    if action == "side" and quote then
      return branch(s, { side = true, quote = quote, prompt = prompt })
    end
    return ui.warn("Choose text within one completed Codex reply.")
  end
  return branch(s, {
    side = action == "side",
    last_turn = message.turn,
    quote = quote,
    prompt = prompt,
  })
end

local function parent(s)
  local id = s.owner or s.parent
  if not id then
    return ui.warn("This conversation has no parent.")
  end
  local native = require("harneov")
  if native.find(s.cwd, id) then
    return native.navigate(s, { id = id })
  end
  ui.request(s, "thread/read", { threadId = id, includeTurns = false }, function(result)
    local thread = result.thread
    if not thread or thread.id ~= id or thread.cwd ~= s.cwd then
      return ui.warn("Parent conversation unavailable in this project.")
    end
    native.navigate(s, thread)
  end)
end

local function fork(s, arg)
  if arg == "" then
    return branch(s, {})
  end
  if arg == "here" then
    return M.from_reply(s, "fork")
  end
  if arg ~= "pick" then
    return ui.warn("Use /fork, /fork here or /fork pick.")
  end
  local choices = {}
  local function page(cursor)
    ui.request(
      s,
      "thread/turns/list",
      { threadId = s.thread, cursor = cursor, itemsView = "full", limit = 20 },
      function(result)
        for _, turn in ipairs(result.data) do
          local title
          for _, item in ipairs(turn.items or {}) do
            if item.type == "userMessage" then
              for _, part in ipairs(item.content) do
                if part.type == "text" then
                  title = part.text
                  break
                end
              end
            end
            if title then
              break
            end
          end
          if turn.status == "completed" and title then
            table.insert(choices, {
              id = turn.id,
              label = turn.id:sub(-6) .. "  " .. require("harneov.history")
                .title({ preview = title })
                :sub(1, 200),
            })
          end
        end
        if result.nextCursor then
          return page(result.nextCursor)
        end
        ui.pick(
          "Fork through turn",
          choices,
          ui.scoped(s, function(c)
            branch(s, { last_turn = c.id })
          end)
        )
      end
    )
  end
  page()
end

local function rename(s, arg)
  local function set(name)
    if not name or vim.trim(name) == "" then
      return
    end
    s:rename(vim.trim(name))
  end
  if arg ~= "" then
    return set(arg)
  end
  vim.ui.input({ prompt = "Conversation name: ", default = s.name or "" }, ui.scoped(s, set))
end

local function menu(s)
  local choices = {}
  for _, name in ipairs(vim.fn.sort(vim.tbl_keys(catalog))) do
    if name ~= "Menu" then
      table.insert(
        choices,
        { action = name:lower(), label = ("/%-14s %s"):format(name:lower(), catalog[name]) }
      )
    end
  end
  ui.pick(
    "Harneov · commands",
    choices,
    ui.scoped(s, function(c)
      if c.action == "steer" then
        vim.ui.input(
          { prompt = "Guidance: " },
          ui.scoped(s, function(text)
            if text then
              s:steer(text)
            end
          end)
        )
      else
        M.run(s, c.action, "")
      end
    end)
  )
end

local handlers = {
  menu = menu,
  answer = require("harneov.questions").open,
  queue = function(s, arg)
    if arg ~= "" then
      return s:send(arg)
    end
    require("harneov.queue").open(s)
  end,
  new = function(s, arg)
    return require("harneov").new(s, arg)
  end,
  fork = fork,
  parent = parent,
  side = function(s, arg)
    return branch(s, { side = true, prompt = arg })
  end,
  rename = rename,
  status = status,
  skills = skills,
  limits = limits,
  mcp = mcp,
  permissions = permission,
  context = context.manage,
  compare = require("harneov.editor").compare,
  changes = require("harneov.editor").quickfix,
  cli = function(s)
    require("harneov.terminal").open(s)
  end,
  steer = function(s, arg)
    s:steer(arg)
  end,
  stop = function(s)
    s:interrupt()
  end,
}
for _, key in ipairs({ "model", "effort", "sessions", "branches", "sides" }) do
  handlers[key] = function(s)
    controls.open(s, key)
  end
end
for _, key in ipairs({ "tools", "agents", "steps", "diff" }) do
  handlers[key] = function(s)
    activity.show(s, key)
  end
end
for _, key in ipairs({ "attach", "buffer", "buffers", "diagnostics", "quickfix" }) do
  handlers[key] = function(s, arg)
    context.attach(s, key, arg)
  end
end
for _, key in ipairs({ "compact", "review" }) do
  handlers[key] = function(s, arg)
    s:operation_start(key, arg)
  end
end
for _, key in ipairs({ "plan", "default" }) do
  handlers[key] = function(s, arg)
    if not s.model then
      return ui.warn("Codex did not report a model for collaboration mode.")
    end
    s.mode = key
    s:update_bar()
    if arg ~= "" then
      return s:send(arg)
    end
  end
end
local idle = {
  plan = true,
  default = true,
  permissions = true,
  compact = true,
  review = true,
  cli = true,
}
local local_action = {
  new = true,
  attach = true,
  buffer = true,
  buffers = true,
  diagnostics = true,
  quickfix = true,
  context = true,
  menu = true,
  stop = true,
}
local aliases =
  { resume = "sessions", help = "menu", approvals = "permissions", agent = "agents", skill = "skills" }
function M.run(s, action, arg)
  action = aliases[action] or action
  arg = arg or ""
  if not handlers[action] then
    return ui.warn("Unknown Codex command. Use /help.")
  end
  if s.cli or s.switching then
    return ui.warn("Wait for the session to return.")
  end
  if idle[action] and s.busy then
    return ui.warn("Wait for the current turn or use /stop.")
  end
  if not local_action[action] then
    if s.client.closed then
      return ui.warn("Codex disconnected. Use :HarneovReset.")
    end
    if not s.thread then
      s.after_connect = function()
        M.run(s, action, arg)
      end
      return
    end
  end
  return handlers[action](s, arg)
end

function M.submit(s, text, revise, clear, steer)
  if not revise and text:sub(1, 1) == "/" then
    if text:sub(1, 2) == "//" then
      text = text:sub(2)
    else
      local key, arg = text:match("^/([^%s]*)%s*(.*)$")
      key = key == "" and "menu" or key:lower()
      if not handlers[aliases[key] or key] then
        return ui.warn("Unknown slash command. Use /help or // to send a literal slash.")
      end
      if key == "queue" and arg ~= "" then
        if s:send(arg) and clear then
          clear()
        end
        return
      end
      if key == "steer" then
        return require("harneov.queue").steer(s, arg, clear)
      end
      if clear then
        clear()
      end
      return M.run(s, key, arg)
    end
  end
  if steer and s.busy and not revise then
    return require("harneov.queue").steer(s, text, clear)
  end
  local sent = s:send(text, revise)
  if sent and clear then
    clear()
  end
  return sent
end
return M
