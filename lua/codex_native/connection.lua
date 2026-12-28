-- Codex holds a writer lock on loaded threads. Fork and resume on the same
-- app server while giving each buffer an independently closable subscription.
local rpc = require("codex_native.rpc")
local requests = require("codex_native.requests")
local servers = {}
local Client = {}
Client.__index = Client

local function owner(server, id)
  if not id then
    return
  end
  for _, session in pairs(server.sessions) do
    if session.thread == id or session.loading_id == id then
      return session
    end
  end
end

local function unsubscribe(server, id)
  if id and not owner(server, id) then
    server.rpc:request("thread/unsubscribe", { threadId = id }, function() end)
  end
end

local function release(server, id, turn)
  if turn then
    server.rpc:request("turn/interrupt", { threadId = id, turnId = turn }, function() end)
  end
  unsubscribe(server, id)
end

function Client:request(method, params, callback)
  if self.closed then
    return
  end
  if method == "turn/start" then
    self.starting = true
  end
  self.server.rpc:request(method, params, function(result, err)
    if method == "turn/start" then
      self.starting = false
      -- :bd may have arrived before Codex assigned the turn ID.
      if self.closed then
        return release(self.server, params.threadId, result and result.turn and result.turn.id)
      end
    end
    if not self.closed then
      callback(result, err)
    elseif
      result
      and result.thread
      and (method == "thread/start" or method == "thread/resume" or method == "thread/fork")
    then
      unsubscribe(self.server, result.thread.id)
    end
  end)
end

function Client:close()
  if self.closed then
    return
  end
  self.closed = true
  local server = self.server
  local session = server.sessions[self]
  server.sessions[self] = nil
  server.waiting[self] = nil
  if not next(server.sessions) then
    servers[session.cwd] = nil
    server.rpc:close()
  elseif not session.cli and not self.starting then
    release(server, session.thread or session.loading_id, not session.stopping and session.turn)
  end
end

function Client.connect(session, ready)
  local root = session.cwd
  local server = servers[root] or { sessions = {}, waiting = {} }
  servers[root] = server
  local client = setmetatable({ server = server }, Client)
  session.client = client
  server.sessions[client] = session
  if server.ready then
    return ready()
  end
  server.waiting[client] = ready
  if server.rpc then
    return
  end
  server.rpc = rpc.start(session.opts.cmd, root, {
    ready = function()
      server.ready = true
      local waiting = server.waiting
      server.waiting = {}
      for peer, callback in pairs(waiting) do
        if not peer.closed then
          callback()
        end
      end
    end,
    event = function(method, params)
      local s = owner(server, params.threadId)
      if s then
        s:event(method, params)
      end
    end,
    request = function(method, params, reply)
      local s = owner(server, params.threadId)
      if not s then
        return reply(nil, { code = -32602, message = "Unknown Codex conversation" })
      end
      requests.handle(s, method, params, reply)
    end,
    exit = function(message)
      servers[root] = nil
      for peer, s in pairs(server.sessions) do
        peer.closed = true
        s:failed(message)
      end
      server.sessions, server.waiting = {}, {}
    end,
  })
end

return Client
