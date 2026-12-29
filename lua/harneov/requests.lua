local M = {}

local function ask(questions, reply, title)
  local answers = vim.empty_dict()
  local function next_question(index)
    local q = questions[index]
    if not q then
      return reply({ answers = answers })
    end
    local function answer(value)
      if value == nil then
        return reply({ answers = answers })
      end
      answers[q.id] = { answers = { value } }
      next_question(index + 1)
    end
    local prompt = title .. " · " .. q.question .. " "
    if q.isSecret then
      return reply(nil, { code = -32602, message = "Secret input is unsupported in this client" })
    end
    if not q.options or #q.options == 0 then
      return vim.ui.input({ prompt = prompt }, answer)
    end
    local choices = vim.deepcopy(q.options)
    if q.isOther then
      table.insert(choices, { label = "Other…", custom = true })
    end
    vim.ui.select(choices, {
      prompt = prompt,
      format_item = function(o)
        return o.label .. (o.description and " — " .. o.description or "")
      end,
    }, function(option)
      if option and option.custom then
        return vim.ui.input({ prompt = prompt }, answer)
      end
      answer(option and option.label)
    end)
  end
  next_question(1)
end

function M.handle(session, method, params, reply)
  if params.threadId and params.threadId ~= session.thread then
    return reply(nil, { code = -32602, message = "Unknown thread" })
  end
  local title = ("Codex #%d · %s"):format(
    session.view.buf,
    vim.fn.strcharpart(session.name or "", 0, 60)
  )
  if method == "item/tool/requestUserInput" then
    return ask(params.questions, reply, title)
  end
  if method == "item/permissions/requestApproval" then
    if not session:readonly() and params.permissions and next(params.permissions) then
      local details = table.concat({
        title,
        "Codex requests additional permissions for this turn",
        params.cwd or session.cwd,
        params.reason or "",
        vim.inspect(params.permissions),
      }, "\n")
      local ok, choice = pcall(vim.fn.confirm, details, "&Decline\n&Allow this turn", 1)
      if ok and choice == 2 then
        return reply({ permissions = params.permissions, scope = "turn" })
      end
    end
    reply({ permissions = vim.empty_dict(), scope = "turn" })
    vim.notify(
      "Codex requested extra permissions. No additional permissions granted.",
      vim.log.levels.WARN
    )
    return
  end
  if method == "mcpServer/elicitation/request" then
    return reply({ action = "decline" })
  end
  local command = method == "item/commandExecution/requestApproval"
  if not command and method ~= "item/fileChange/requestApproval" then
    return reply(nil, { code = -32601, message = "Unsupported Codex request: " .. method })
  end

  if session:readonly() then
    return reply({ decision = "decline" })
  end
  local item = session.items[params.itemId] or {}
  local detail = command and (params.command or item.command) or nil
  if not command and item.changes and #item.changes > 0 then
    local rows = {}
    for _, change in ipairs(item.changes) do
      table.insert(rows, change.path .. "\n" .. change.diff)
    end
    detail = table.concat(rows, "\n")
  end
  if not detail then
    return reply({ decision = "decline" })
  end
  local prompt = table.concat({
    title,
    command and "Codex asks to run a command" or "Codex asks to apply file changes",
    params.cwd or session.cwd,
    params.reason or "",
    detail,
    params.grantRoot and ("Requested root: " .. params.grantRoot) or "",
    params.networkApprovalContext and vim.inspect(params.networkApprovalContext) or "",
  }, "\n")
  local ok, choice = pcall(vim.fn.confirm, prompt, "&Decline\n&Allow once", 1)
  reply({ decision = ok and choice == 2 and "accept" or "decline" })
end

return M
