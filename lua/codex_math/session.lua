local rpc = require("codex_math.rpc")
local requests = require("codex_math.requests")
local Session = {}
Session.__index = Session

function Session:failed(message)
  self.busy, self.turn, self.queued = false, nil, nil
  self.view:finish()
  self.view:message("Error", message)
  self.view:status(self.client and not self.client.closed and "Ready" or "Disconnected")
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
      client:request("thread/start", {
        cwd = self.cwd,
        model = self.opts.model,
        sandbox = self.opts.sandbox,
        approvalPolicy = self.opts.approval_policy,
      }, function(result, err)
        if err or not (result and result.thread and result.thread.id) then
          return client:fail(err or "No thread ID returned by Codex")
        end
        self.thread = result.thread.id
        self.view:status("Ready")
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
  self.view:status("Thinking…")
  self.client:request("turn/start", {
    threadId = self.thread,
    input = { { type = "text", text = prompt, text_elements = {} } },
  }, function(result, err)
    if err or not (result and result.turn) then
      return self:failed(err or "No turn returned")
    end
    if not self.busy then
      return
    end
    self.turn = result.turn.id
    if self.stopping then
      self:interrupt()
    end
  end)
end

function Session:send(text)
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
  self.view:message("You", text)
  self.busy, self.queued, self.stopping = true, text, false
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
    self.busy, self.queued = false, nil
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
  if p.threadId ~= self.thread or not self.busy then
    return
  end
  local id = p.turnId or (p.turn and p.turn.id)
  if self.turn and id and id ~= self.turn then
    return
  end
  local view, item = self.view, p.item
  if method == "item/agentMessage/delta" then
    view:delta(p.itemId, p.delta)
  elseif method == "item/started" then
    if activity[item.type] then
      view:status(activity[item.type])
    end
    if item.type == "commandExecution" or item.type == "fileChange" then
      self.items[item.id] = item
    end
  elseif method == "item/completed" then
    self.items[item.id] = nil
    if item.type == "agentMessage" or item.type == "plan" then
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
    elseif p.turn.status == "interrupted" then
      view:status("Stopped")
    else
      view:status("Ready")
    end
  end
end

function Session.new(cwd, opts, view)
  local self = setmetatable({ cwd = cwd, opts = opts, view = view, items = {} }, Session)
  self:start()
  return self
end

return Session
