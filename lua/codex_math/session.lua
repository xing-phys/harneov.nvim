local rpc = require("codex_math.rpc")
local requests = require("codex_math.requests")
local Passage = require("codex_math.passage")
local history = require("codex_math.history")
local Session = {}
Session.__index = Session

function Session:failed(message)
  self.busy, self.turn, self.queued, self.switching = false, nil, nil, false
  self.revising, self.replacement = nil, nil
  self.view:finish()
  self.view:message("Error", message)
  self.view:status(self.client and not self.client.closed and "Ready" or "Disconnected")
end

function Session:update_bar()
  self.view:bar(self.model, self.effort, self.remaining, self.thread)
end

function Session:adopt(result)
  local t = result.thread
  self.thread = t.id
  self.model = result.model or t.model or self.opts.model
  self.effort = self.opts.effort or result.reasoningEffort or t.reasoningEffort
  self.override_model, self.override_effort = false, self.opts.effort ~= nil
  self.initial_policy = { sandboxPolicy = result.sandbox, approvalPolicy = result.approvalPolicy }
  self.restore_policy, self.remaining, self.picker = nil, nil, nil
  self.stopping, self.items = false, {}
  self:update_bar()
  self.view:status("Ready")
end

function Session:thread_params()
  return {
    cwd = self.cwd,
    model = self.opts.model,
    sandbox = self.opts.sandbox,
    approvalPolicy = self.opts.approval_policy,
  }
end

function Session:switch(target)
  local view = self.view
  if self.busy or self.switching or self.client.closed then
    return
  end
  if view.passage then
    return vim.notify(
      "Dismiss the attached passage with x before switching sessions.",
      vim.log.levels.WARN
    )
  end
  if view.draft and vim.api.nvim_buf_is_valid(view.draft) then
    local draft = table.concat(vim.api.nvim_buf_get_lines(view.draft, 0, -1, false), "\n")
    if draft ~= "" or vim.fn.bufwinid(view.draft) ~= -1 then
      return vim.notify(
        "Send or clear the current draft and close the composer first.",
        vim.log.levels.WARN
      )
    end
  end
  if target and target.status and target.status.type == "active" then
    return vim.notify("That session is still running.", vim.log.levels.WARN)
  end
  local params = self:thread_params()
  if target then
    params.threadId = target.id
    params.excludeTurns = target.historyMode == "paginated"
  end
  self.switching, self.picker = true, nil
  view:status(target and "Loading history…" or "Starting session…")
  local function unsubscribe(id)
    self.client:request("thread/unsubscribe", { threadId = id }, function() end)
  end
  local function failed(err)
    self.switching = false
    view:status("Ready")
    vim.notify("Cannot switch Codex sessions: " .. err, vim.log.levels.ERROR)
  end
  -- Keep the current transcript and thread until the entire replacement is ready.
  self.client:request(target and "thread/resume" or "thread/start", params, function(result, err)
    local t = result and result.thread
    if err or not (t and t.id) then
      return failed(err or "Missing thread ID")
    end
    if (target and t.id ~= target.id) or (t.cwd and t.cwd ~= self.cwd) then
      if t.id ~= self.thread then
        unsubscribe(t.id)
      end
      return failed("Unexpected conversation or working directory")
    end
    local function install(messages, history_err)
      if history_err then
        unsubscribe(t.id)
        return failed(history_err)
      end
      local old = self.thread
      if view.draft and vim.api.nvim_buf_is_valid(view.draft) then
        vim.api.nvim_buf_delete(view.draft, { force = true })
        view.draft = nil
      end
      view:restore(messages)
      self:adopt(result)
      self.switching = false
      if old ~= t.id then
        unsubscribe(old)
      end
    end
    if target then
      history.load(self.client, t, install)
    else
      install({})
    end
  end)
end

function Session:start()
  self.view:status("Connecting…")
  self.client = rpc.start(self.opts.cmd, self.cwd, {
    exit = function(error)
      self:failed(error)
    end,
    request = function(...)
      requests.handle(self, ...)
    end,
    event = function(...)
      self:event(...)
    end,
    ready = function(client)
      client:request("thread/start", self:thread_params(), function(result, err)
        if err or not (result and result.thread and result.thread.id) then
          return client:fail(err or "No thread ID returned by Codex")
        end
        self:adopt(result)
        local callback = self.after_connect
        self.after_connect = nil
        if callback and not self.busy then
          callback()
        end
        if self.queued then
          self:begin()
        end
      end)
    end,
  })
end

function Session:begin()
  local prompt = self.queued
  self.queued = nil
  self.view:status(self.revising and "Revising…" or "Thinking…")
  local params = {
    threadId = self.thread,
    model = self.override_model and self.model or nil,
    effort = self.override_effort and self.effort or nil,
    input = { { type = "text", text = prompt, text_elements = {} } },
  }
  if self.view.passage then
    params.sandboxPolicy = { type = "readOnly", networkAccess = false }
    params.approvalPolicy = "never"
    if self.revising then
      params.outputSchema = Passage.schema
    end
    self.restore_policy = true
  elseif self.restore_policy then
    -- Turn policy overrides can carry forward on the thread.
    params = vim.tbl_extend("force", params, self.initial_policy)
  end
  self.client:request("turn/start", params, function(result, err)
    if err or not (result and result.turn) then
      return self:failed(err or "No turn returned")
    end
    if not self.busy then
      return
    end
    if not self.view.passage then
      self.restore_policy = nil
    end
    self.turn = result.turn.id
    if self.stopping then
      self:interrupt()
    end
  end)
end

function Session:send(text, revise)
  if self.switching then
    return false
  end
  if not text:find("%S") then
    return false
  end
  if self.busy then
    vim.notify("Codex is still working. Use :CodexStop to interrupt.", vim.log.levels.WARN)
    return false
  end
  if self.client.closed then
    vim.notify("Codex disconnected. Use :CodexReset to start a new thread.", vim.log.levels.WARN)
    return false
  end
  local passage = self.view.passage
  if revise and not passage then
    vim.notify("Select a passage to revise.", vim.log.levels.WARN)
    return false
  end
  if passage and not passage:range() then
    return false
  end
  -- Never leave the previous suggestion actionable after a failed refinement.
  if revise then
    passage.proposal = nil
  end
  self.revising, self.replacement = revise, nil
  self.view:message(revise and "Revision request" or "You", text)
  self.picker = nil
  self.busy, self.queued, self.stopping = true, passage and passage:prompt(text, revise) or text, false
  if self.thread then
    self:begin()
  end
  return true
end

function Session:interrupt()
  if not self.busy then
    return
  end
  if self.queued then
    self.busy, self.queued, self.revising = false, nil, nil
    self.view:message("Stopped", "Cancelled before sending.")
    return
  end
  self.stopping = true
  self.view:status("Stopping…")
  if not self.turn then
    return
  end
  self.client:request("turn/interrupt", { threadId = self.thread, turnId = self.turn }, function(_, err)
    if err and self.busy then
      self.view:status("Working…")
      vim.notify(err, vim.log.levels.ERROR)
    end
  end)
end

local activity = {
  commandExecution = "Running a command…",
  fileChange = "Editing files…",
  webSearch = "Searching…",
  mcpToolCall = "Using a tool…",
  imageGeneration = "Generating an image…",
}

function Session:event(method, p)
  if not self.thread or p.threadId ~= self.thread then
    return
  end
  local id = p.turnId or (p.turn and p.turn.id)
  if self.turn and id and id ~= self.turn then
    return
  end
  if method == "thread/tokenUsage/updated" then
    local usage = p.tokenUsage
    local limit = usage.modelContextWindow
    self.remaining = nil
    if limit and limit > 0 and usage.last and usage.last.totalTokens then
      self.remaining =
        math.max(0, math.min(100, math.floor(100 * (1 - usage.last.totalTokens / limit) + 0.5)))
    end
    self:update_bar()
    return
  end
  if not self.busy then
    return
  end
  local view, item = self.view, p.item
  if method == "item/agentMessage/delta" then
    if not self.revising then
      view:delta(p.itemId, p.delta)
    end
  elseif method == "item/started" then
    if activity[item.type] then
      view:status(activity[item.type])
    end
    if item.type == "commandExecution" or item.type == "fileChange" then
      self.items[item.id] = item
    end
  elseif method == "item/completed" then
    self.items[item.id] = nil
    if self.revising then
      -- Suppress raw JSON deltas and ignore progress messages. Only publish
      -- the structured result once the whole turn succeeds.
      if item.type == "agentMessage" and (not item.phase or item.phase == "final_answer") then
        self.replacement = item.text
      end
    elseif item.type == "agentMessage" or item.type == "plan" then
      view:complete(item.id, item.text)
    elseif item.type == "imageGeneration" and item.savedPath then
      view:message("Image", "![Generated image](<" .. item.savedPath .. ">)")
    end
  elseif method == "error" and p.willRetry then
    view:status("Retrying…")
  elseif method == "turn/completed" then
    self.turn, self.busy, self.items = nil, false, {}
    view:finish()
    if p.turn.status == "failed" then
      self:failed(p.turn.error and p.turn.error.message or "Turn failed")
    elseif p.turn.status == "interrupted" or self.stopping then
      view:status("Stopped")
    else
      if self.revising and p.turn.status == "completed" then
        view.passage:preview(view, self.replacement)
      end
      view:status("Ready")
    end
    self.revising, self.replacement = nil, nil
  end
end

function Session.new(cwd, opts, view)
  local self = setmetatable({ cwd = cwd, opts = opts, view = view, items = {} }, Session)
  self:start()
  return self
end

return Session
