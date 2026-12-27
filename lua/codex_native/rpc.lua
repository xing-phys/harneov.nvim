-- Codex app-server stdio is newline-delimited JSON, not LSP framing.
local Client = {}
Client.__index = Client

function Client:close()
  if self.closed then
    return
  end
  self.closed = true
  self.pending = {}
  if self.job then
    pcall(vim.fn.jobstop, self.job)
  end
end

function Client:fail(message)
  if self.closed then
    return
  end
  self:close()
  self.handlers.exit(message)
end

function Client:write(msg)
  if self.closed then
    return
  end
  local ok, bytes = pcall(vim.fn.chansend, self.job, vim.json.encode(msg) .. "\n")
  if not ok or bytes == 0 then
    self:fail("Could not write to Codex")
  end
end

function Client:request(method, params, callback)
  if self.closed then
    return
  end
  self.seq = self.seq + 1
  self.pending[self.seq] = callback
  self:write({ id = self.seq, method = method, params = params })
end

function Client:receive(line)
  if self.closed or line == "" then
    return
  end
  local ok, msg = pcall(vim.json.decode, line, { luanil = { object = true } })
  if not ok or type(msg) ~= "table" then
    return self:fail("Invalid JSON from Codex app-server")
  end
  if msg.method and msg.id ~= nil then
    -- Server request IDs are independent of our own request IDs.
    self.handlers.request(msg.method, msg.params or {}, function(result, err)
      self:write({ id = msg.id, result = result, error = err })
    end)
  elseif msg.method then
    self.handlers.event(msg.method, msg.params or {})
  elseif msg.id ~= nil then
    local cb = self.pending[msg.id]
    self.pending[msg.id] = nil
    if cb then
      cb(msg.result, msg.error and msg.error.message)
    end
  end
end

local M = {}

function M.start(cmd, cwd, handlers)
  local self = setmetatable({ seq = 0, pending = {}, handlers = handlers }, Client)
  local partial, stderr = "", ""
  local ok, job = pcall(vim.fn.jobstart, cmd, {
    cwd = cwd,
    on_stdout = function(_, lines)
      -- A callback can contain half a UTF-8 character or several complete events.
      lines[1] = partial .. lines[1]
      partial = lines[#lines]
      for i = 1, #lines - 1 do
        self:receive(lines[i])
      end
    end,
    on_stderr = function(_, lines)
      stderr = (stderr .. table.concat(lines, "\n")):sub(-1500)
    end,
    on_exit = function(_, code)
      self.job = nil
      if partial ~= "" then
        self:receive(partial)
      end
      self:fail(("Codex exited (%d). %s"):format(code, vim.trim(stderr)))
    end,
  })
  if not ok or job <= 0 then
    self:fail("Cannot start " .. cmd[1] .. ". Check :checkhealth codex_native and your PATH.")
    return self
  end
  self.job = job
  self:request("initialize", {
    clientInfo = { name = "codex_native_nvim", title = "Codex Native for Neovim", version = "0.2.0" },
    capabilities = { experimentalApi = true },
  }, function(_, err)
    if err then
      return self:fail(err)
    end
    self:write({ method = "initialized" })
    handlers.ready(self)
  end)
  return self
end

return M
