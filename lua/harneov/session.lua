local Connection = require("harneov.connection")
local Passage = require("harneov.passage")
local history = require("harneov.history")
local activity = require("harneov.activity")
local context = require("harneov.context")
local ui = require("harneov.ui")
local questions = require("harneov.questions")
local queue = require("harneov.queue")
local Session = {}
Session.__index = Session

function Session:failed(message)
  queue.pause(self)
  questions.clear(self)
  self.busy, self.turn, self.queued, self.switching, self.cli = false, nil, nil, false, nil
  self.revising, self.replacement, self.operation, self.items = nil, nil, nil, {}
  self.view.pending_steers = nil
  self.view:finish()
  activity.finish(self)
  self.view:message("Error", message)
  self.view:status(self.client and not self.client.closed and "Ready" or "Disconnected")
end

function Session:update_bar()
  self.view:bar(
    self.model,
    self.effort,
    self.remaining,
    self.thread,
    self.mode,
    self.policy,
    self.questions
  )
end

function Session:set_name(name)
  self.name = ui.single(name)
  self.view:set_title(self.name, self.owner)
end

function Session:rename(name)
  ui.request(self, "thread/name/set", { threadId = self.thread, name = name }, function()
    self.auto_title = false
    self:set_name(name)
  end)
end

function Session:adopt(result)
  questions.clear(self)
  local t = result.thread
  self.thread = t.id
  self.history_mode = t.historyMode
  self.mode = result.collaborationMode and result.collaborationMode.mode
  self.parent = t.forkedFromId
  self.owner = t.attachedToThreadId
  self.view.parent = self.owner or self.parent
  self.auto_title = not t.name and not (t.preview and t.preview ~= "") or t.name == "New conversation"
  self:set_name(self.auto_title and "New conversation" or history.title(t))
  self.policy, self.usage, self.operation, self.turn_start = nil, nil, nil, nil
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

function Session:can_handoff()
  local view = self.view
  if self.busy or self.switching or self.client.closed or self.cli then
    return
  end
  if view.passage then
    return vim.notify(
      "Use :HarneovDismiss to detach the passage before CLI handoff.",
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
  if #self.attachments > 0 then
    ui.warn("Send or clear attachments with /context first.")
    return false
  end
  return true
end

-- A buffer adopts a thread once. Only CLI handoff reloads that same thread.
function Session:load(target, spec, done)
  local params = self:thread_params()
  local method = "thread/start"
  if target then
    self.switching = true
    self.view:status("Loading history…")
    method = spec.fork and "thread/fork" or "thread/resume"
    params.threadId = target.id
    params.excludeTurns = target.historyMode == "paginated"
    params.lastTurnId = spec.last_turn
    params.beforeTurnId = spec.before_turn
    params.attachToSource = spec.side or nil
  else
    params.historyMode = "paginated"
  end
  self.client:request(method, params, function(result, err)
    local t = result and result.thread
    local function fail(message)
      self.switching = false
      done(message)
    end
    if err or not (t and t.id) then
      return fail(err or "Missing thread ID")
    end
    if target and ((not spec.fork and t.id ~= target.id) or (spec.fork and t.id == target.id)) then
      return fail("Unexpected thread ID")
    end
    self.loading_id = t.id
    if t.cwd and t.cwd ~= self.cwd then
      return fail("Unexpected working directory")
    end
    if spec.side and t.attachedToThreadId ~= target.id then
      return fail("This Codex server did not attach the fork to the parent.")
    end
    local function install(messages, history_err)
      if history_err then
        return fail(history_err)
      end
      if target then
        activity.reset(self)
        self.view:restore(messages)
        activity.restore(self, messages)
        self.has_turn = #messages > 0
      end
      local early_title = self.early_title
      self:adopt(result)
      self.switching, self.loading_id, self.early_title = false, nil, nil
      if early_title and self.auto_title then
        self:set_name(early_title)
        self.auto_title = false
      end
      done()
    end
    if target then
      history.load(self.client, t, install)
    else
      install()
    end
  end)
end

function Session:start(target, spec, done)
  self.view:status("Connecting…")
  Connection.connect(self, function()
    self:load(target, spec, function(err)
      if err then
        if target then
          return done(err)
        end
        self.client:close()
        return self:failed(err)
      end
      done()
      local callback = self.after_connect
      self.after_connect = nil
      if callback and not self.busy then
        callback()
      end
      if self.queued then
        self:begin()
      end
    end)
  end)
end

function Session:begin()
  local input = self.queued
  self.queued = nil
  self:reset_turn()
  self.view:status(self.revising and "Revising…" or "Thinking…")
  local params = {
    threadId = self.thread,
    model = self.override_model and self.model or nil,
    effort = self.override_effort and self.effort or nil,
    input = input,
  }
  if self.mode then
    params.collaborationMode = {
      mode = self.mode,
      settings = {
        model = self.model,
        reasoning_effort = self.effort or vim.NIL,
        developer_instructions = vim.NIL,
      },
    }
  end
  local readonly = self:readonly()
  if readonly then
    params.sandboxPolicy = { type = "readOnly", networkAccess = false }
    params.approvalPolicy = "never"
    if self.revising then
      params.outputSchema = Passage.schema
    end
    self.restore_policy = true
  elseif self.restore_policy or self.policy == "ask" then
    -- Turn policy overrides can carry forward on the thread.
    params = vim.tbl_extend("force", params, self.initial_policy)
    if self.policy == "ask" then
      params.approvalPolicy = "untrusted"
    end
  end
  self.client:request("turn/start", params, function(result, err)
    if err or not (result and result.turn) then
      return self:failed(err or "No turn returned")
    end
    if not self.busy then
      return
    end
    self.restore_policy = readonly or self.policy == "ask"
    self.turn = result.turn.id
    self.has_turn = true
    if self.stopping then
      self:interrupt()
    end
  end)
end

function Session:submit(input)
  self.picker = nil
  self.busy, self.queued, self.stopping = true, input, false
  if self.thread then
    self:begin()
  end
  return true
end

function Session:send(text, revise)
  if self.switching or self.cli then
    return false
  end
  if not text:find("%S") then
    return false
  end
  if self.busy and (revise or self.revising or self.operation or self.stopping) then
    vim.notify("Codex is still working. Use :HarneovStop to interrupt.", vim.log.levels.WARN)
    return false
  end
  if self.client.closed then
    vim.notify("Codex disconnected. Use :HarneovReset to start a new thread.", vim.log.levels.WARN)
    return false
  end
  local passage = revise and self.view.passage
  if revise and not passage then
    vim.notify("Select a passage to revise.", vim.log.levels.WARN)
    return false
  end
  if passage and not passage:range() then
    return false
  end
  local input, labels, quotes = context.build(self, text, passage and passage:prompt(text) or text)
  if not input then
    ui.warn(labels)
    return false
  end
  if self.busy or (#self.queue > 0 and not revise) then
    table.insert(
      self.queue,
      { text = text, input = input, labels = labels, quotes = quotes, attachments = self.attachments }
    )
    self.attachments = {}
    context.update(self)
    return true
  end
  if not self.thread or self.auto_title then
    local title = vim.fn.strcharpart(ui.single(text), 0, 72)
    if not self.thread then
      self.early_title = title
    else
      self.auto_title = false
      self:set_name(title)
      if self.owner or self.parent then
        self:rename(title)
      end
    end
  end
  self.attachments = {}
  context.update(self)
  -- Never leave the previous suggestion actionable after a failed refinement.
  if revise then
    passage.proposal = nil
  end
  self.revising, self.replacement = revise, nil
  return self:dispatch({ text = text, input = input, labels = labels, quotes = quotes })
end

function Session:dispatch(entry)
  local text, input, labels, quotes = entry.text, entry.input, entry.labels, entry.quotes
  if labels then
    self.view:message("Context", labels)
  end
  self.view:message(self.revising and "Revision request" or "You", context.with_quotes(text, quotes))
  if #quotes > 0 then
    self.view:latest()
  end
  return self:submit(input)
end

function Session:interrupt()
  queue.pause(self)
  if not self.busy then
    return
  end
  if self.queued then
    self.busy, self.queued, self.revising = false, nil, nil
    self.view:message("Stopped", "Cancelled before sending.")
    return
  end
  self.stopping = true
  questions.clear(self)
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

local activity_labels = {
  commandExecution = "Running a command…",
  fileChange = "Editing files…",
  webSearch = "Searching…",
  mcpToolCall = "Using a tool…",
  imageGeneration = "Generating an image…",
}

function Session:readonly()
  return self.revising == true or self.policy == "read" or self.mode == "plan"
end

function Session:reset_turn()
  questions.clear(self)
  self.review, self.last_answer = nil, nil
  self.turn_start = #self.order + 1
  self.diff, self.plan, self.explanation, self.items = nil, {}, nil, {}
  self.view.interrupted_reply = nil
end

function Session:operation_start(kind, instructions)
  if self.busy or self.switching or self.cli then
    return ui.warn("Wait for this turn to finish.")
  end
  if self.view.passage or #self.attachments > 0 then
    return ui.warn("Detach the passage and clear queued context first.")
  end
  if self:readonly() and kind == "review" then
    return ui.warn("Leave plan or read-only mode before starting a separate review.")
  end
  local params, method = { threadId = self.thread }, "thread/compact/start"
  if kind == "review" then
    method = "review/start"
    params.delivery = "inline"
    params.target = instructions ~= "" and { type = "custom", instructions = instructions }
      or { type = "uncommittedChanges" }
  end
  self.picker = nil
  self:reset_turn()
  self.operation, self.busy, self.stopping = kind, true, false
  self.view:status(kind == "review" and "Reviewing…" or "Compacting…")
  self.client:request(method, params, function(result, err)
    if self.operation ~= kind then
      return
    end
    if err then
      return self:failed(err)
    end
    if result and result.turn then
      self.turn = result.turn.id
      if self.stopping then
        self:interrupt()
      end
    end
  end)
end

function Session:steer(text, done, input)
  if not self.turn or self.stopping or self.operation or self.revising then
    return ui.warn("Steering requires an active general chat turn.")
  end
  if not text:find("%S") then
    return ui.warn("Use /steer followed by guidance.")
  end
  local turn = self.turn
  local view = self.view
  local pending = view.pending_steers or {}
  view.pending_steers = pending
  local entry = { text = text }
  table.insert(pending, entry)
  view:status(view.state)
  self.client:request(
    "turn/steer",
    {
      threadId = self.thread,
      expectedTurnId = turn,
      input = input or { { type = "text", text = text, text_elements = {} } },
    },
    ui.scoped(self, function(_, err)
      if self.turn == turn then
        for i, steer in ipairs(pending) do
          if steer == entry then
            table.remove(pending, i)
            break
          end
        end
        if not err then
          view:guidance(text, turn)
        end
        view:status(err and view.state or "Guidance received")
      end
      if done then
        done(err)
      end
      if err then
        return ui.warn("turn/steer · " .. err)
      end
    end)
  )
  return true
end

function Session:event(method, p)
  if not self.thread or p.threadId ~= self.thread then
    return
  end
  local id = p.turnId or (p.turn and p.turn.id)
  if self.turn and id and id ~= self.turn then
    return
  end
  if method == "thread/name/updated" then
    self.auto_title = false
    self:set_name(p.threadName or p.name)
    return
  end
  if method == "thread/compacted" then
    self.remaining, self.usage = nil, nil
    self:update_bar()
    if self.operation == "compact" and not self.turn then
      self.busy, self.operation = false, nil
      self.view:status("Compacted")
    end
    return
  end
  if method == "thread/tokenUsage/updated" then
    local usage = p.tokenUsage
    self.usage = usage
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
  activity.event(self, method, p)
  if method == "turn/started" and self.operation then
    self.turn = p.turn.id
    if self.stopping then
      self:interrupt()
    end
  elseif method == "item/agentMessage/delta" or method == "item/plan/delta" then
    if not self.revising then
      view:delta(p.itemId, p.delta, id or self.turn)
    end
  elseif method == "item/started" then
    if activity_labels[item.type] then
      view:status(activity_labels[item.type])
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
      self.last_answer = item.text
      view:complete(item.id, item.text, id or self.turn)
      if
        item.type == "agentMessage"
        and item.questions
        and #item.questions > 0
        and not self.operation
        and not self.stopping
      then
        questions.receive(self, item)
      end
    elseif item.type == "exitedReviewMode" and item.review then
      self.review = item.review
    elseif item.type == "contextCompaction" then
      self.remaining, self.usage = nil, nil
      self:update_bar()
    elseif item.type == "imageGeneration" and item.savedPath then
      view:message("Image", "![Generated image](<" .. item.savedPath .. ">)")
    end
  elseif method == "error" and p.willRetry then
    view:status("Retrying…")
  elseif method == "turn/completed" then
    self.turn, self.busy, self.items = nil, false, {}
    view:finish()
    activity.finish(self)
    if self.review and self.review ~= self.last_answer then
      view:message("Review", self.review)
    end
    view.pending_steers, view.interrupted_reply = nil, nil
    local operation = self.operation
    self.operation = nil
    if p.turn.status == "failed" then
      self:failed(p.turn.error and p.turn.error.message or "Turn failed")
    elseif p.turn.status == "interrupted" or self.stopping then
      queue.pause(self)
      questions.clear(self)
      view:status("Stopped")
    else
      questions.refresh(self)
      if self.revising and p.turn.status == "completed" then
        view.passage:preview(view, self.replacement)
      end
      view:status(operation == "compact" and "Compacted" or "Ready")
    end
    self.revising, self.replacement = nil, nil
    if p.turn.status == "completed" and not self.stopping then
      queue.advance(self)
    end
  end
end

function Session.new(cwd, opts, view)
  local self = setmetatable({ cwd = cwd, opts = opts, view = view, items = {} }, Session)
  self.attachments = {}
  self.queue = {}
  view.queue = self.queue
  self.view.attachments = {}
  activity.reset(self)
  return self
end

return Session
