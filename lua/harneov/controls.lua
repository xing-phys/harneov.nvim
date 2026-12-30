local history = require("harneov.history")
local M = {}

local function warn(message)
  vim.notify(message, vim.log.levels.WARN)
end

local pick = require("harneov.ui").pick

local function marked(active, text)
  return (active and "●  " or "   ") .. text
end

local function supported(model, effort)
  for _, option in ipairs(model.supportedReasoningEfforts or {}) do
    if option.reasoningEffort == effort then
      return true
    end
  end
  return false
end

local function model_picker(session, models, select_effort, valid)
  local choices = {}
  for _, model in ipairs(models) do
    local current = model.model == session.model or model.id == session.model
    if select_effort and current then
      for _, option in ipairs(model.supportedReasoningEfforts or {}) do
        local effort = option.reasoningEffort
        table.insert(choices, {
          label = marked(effort == session.effort, effort .. "  " .. (option.description or "")),
          effort = effort,
        })
      end
      break
    elseif not select_effort and not model.hidden then
      local name = model.displayName or model.model
      if name ~= model.model then
        name = name .. "  ·  " .. model.model
      end
      table.insert(choices, { label = marked(current, name), model = model, current = current })
    end
  end
  local title = select_effort and ("Reasoning effort · " .. (session.model or "default model"))
    or "Codex model"
  pick(title, choices, function(choice)
    if not valid() or choice.current then
      return
    end
    if select_effort then
      session.effort = choice.effort
    else
      local model = choice.model
      session.model = model.model
      session.remaining, session.usage = nil, nil
      if not supported(model, session.effort) then
        session.effort = model.defaultReasoningEffort
      end
      session.override_model = true
    end
    session.override_effort = true
    session:update_bar()
  end)
end

local function tree(threads)
  local entries, children, sorted, seen = {}, {}, {}, {}
  for _, t in ipairs(threads) do
    entries[t.id] = t
  end
  for _, t in ipairs(threads) do
    local parent = t.forkedFromId
    if parent and entries[parent] then
      children[parent] = children[parent] or {}
      table.insert(children[parent], t)
    end
  end
  local function visit(t, depth)
    if seen[t.id] then
      return
    end
    seen[t.id] = true
    t.depth = depth
    table.insert(sorted, t)
    for _, child in ipairs(children[t.id] or {}) do
      visit(child, depth + 1)
    end
  end
  for _, t in ipairs(threads) do
    if not entries[t.forkedFromId] then
      visit(t, 0)
    end
  end
  for _, t in ipairs(threads) do
    visit(t, 0)
  end
  return sorted
end

local function thread_picker(session, rows, valid, action, quote)
  local native = require("harneov")
  local sides = action == "sides"
  local owner = sides and session.thread or nil
  local threads, seen = {}, {}
  -- Empty local threads may not yet be in the server's saved session list.
  for _, s in ipairs(native.live(session.cwd, owner)) do
    table.insert(
      threads,
      { id = s.thread, name = s.name, forkedFromId = s.parent, buf = s.view.buf, busy = s.busy }
    )
    seen[s.thread] = true
  end
  for _, t in ipairs(rows) do
    if t.attachedToThreadId == owner and not seen[t.id] and t.cwd == session.cwd and not t.ephemeral then
      table.insert(threads, t)
      seen[t.id] = true
    end
  end
  if action == "branches" then
    threads = tree(threads)
  end
  local choices = {}
  if action == "launch" then
    table.insert(choices, { label = "+ New session" })
  end
  for _, thread in ipairs(threads) do
    local date = thread.buf and ("#%d  %s"):format(thread.buf, thread.busy and "Working" or "Open")
      or os.date("%Y-%m-%d %H:%M", thread.updatedAt or thread.createdAt or 0)
    local source = thread.source == "cli" and "CLI" or "Codex"
    local indent = string.rep("  ", thread.depth or 0)
      .. (thread.forkedFromId and not sides and "↳ " or "")
    local text = ("%s%s  %s  %s  %s"):format(
      indent,
      date,
      source,
      thread.id:sub(-6),
      history.title(thread)
    )
    table.insert(choices, { label = marked(thread.id == session.thread, text), thread = thread })
  end
  if #choices == 0 then
    return warn(
      sides and "No side chats yet. Use gS to start one." or "No saved Codex sessions in " .. session.cwd
    )
  end
  pick(
    sides and ("Side chats · " .. session.name)
      or (action == "branches" and "Codex branches · " or "Codex sessions · ")
        .. vim.fs.basename(session.cwd),
    choices,
    function(choice)
      if not valid() then
        return
      end
      if action == "launch" then
        session.select(choice.thread)
      elseif choice.thread.id ~= session.thread then
        native.navigate(session, choice.thread, { beside = sides, quote = quote })
      end
    end
  )
end

-- One short-lived reader can list multiple projects without taking a
-- writer lock or creating a thread in any of them.
function M.reader(cmd, cwd, ready, failed)
  return require("harneov.rpc").start(cmd, cwd, {
    ready = ready,
    exit = failed,
    event = function() end,
    request = function(_, _, reply)
      reply(nil, { code = -32601, message = "Unsupported during session selection" })
    end,
  })
end

function M.list(client, cwd, owner, valid, done)
  local params = { limit = 100 }
  if cwd then
    params.cwd = cwd
    params.sortKey = "updated_at"
    params.currentAccountOnly = true
    if owner then
      params.attachedToThreadId = owner
    else
      params.sourceKinds = { "cli", "vscode", "appServer" }
    end
  end
  local rows = {}
  local function page(cursor)
    params.cursor = cursor
    client:request(cwd and "thread/list" or "model/list", params, function(result, err)
      if not valid() then
        return
      end
      if err or not (result and result.data) then
        return done(nil, err or "No list returned by Codex")
      end
      vim.list_extend(rows, result.data)
      if result.nextCursor then
        return page(result.nextCursor)
      end
      done(rows)
    end)
  end
  page()
end

function M.launch(cmd, cwd, valid, select)
  return M.reader(cmd, cwd, function(client)
    M.list(client, cwd, nil, valid, function(rows, err)
      client:close()
      if err then
        return warn(err)
      end
      thread_picker({ cwd = cwd, select = select }, rows, valid, "launch")
    end)
  end, warn)
end

function M.open(session, action, quote)
  local threads = action == "sessions" or action == "branches" or action == "sides"
  if session.client.closed then
    return warn("Codex disconnected. Use :HarneovReset.")
  end
  if (session.busy and not threads) or session.switching then
    return warn("Wait for Codex to finish first.")
  end
  if not session.thread then
    session.after_connect = function()
      M.open(session, action, quote)
    end
    return
  end

  if action == "sides" and quote then
    local native = require("harneov")
    local open = native.live(session.cwd, session.thread)
    if #open == 1 then
      return native.navigate(session, { id = open[1].thread }, { beside = true, quote = quote })
    end
  end

  -- Ignore late results after another picker, thread switch, or buffer close.
  local token = {}
  session.picker = token
  local function valid()
    return session.picker == token
      and not session.client.closed
      and (threads or not session.busy)
      and not session.switching
  end
  local owner = action == "sides" and session.thread or nil
  M.list(session.client, threads and session.cwd or nil, owner, valid, function(rows, err)
    if err then
      return warn(err)
    end
    if threads then
      return thread_picker(session, rows, valid, action, quote)
    end
    model_picker(session, rows, action == "effort", valid)
  end)
end

return M
