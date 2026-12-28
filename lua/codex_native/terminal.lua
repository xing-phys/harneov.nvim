-- User-initiated handoff for capabilities only available in the official TUI.
local api = vim.api
local ui = require("codex_native.ui")
local M = {}
function M.open(s)
  if not s:can_handoff() then
    return
  end
  if s.opts.cmd[2] ~= "app-server" or #s.opts.cmd ~= 2 then
    return ui.warn("CLI handoff requires a local Codex app-server command without overrides.")
  end
  if s.opts.sandbox or s.opts.approval_policy or s.mode == "plan" or s.policy then
    return ui.warn("The CLI uses its own policy. Restore normal mode and default permissions first.")
  end
  local target = s.has_turn and { id = s.thread, historyMode = s.history_mode } or nil
  local cmd = { s.opts.cmd[1] }
  if target then
    vim.list_extend(cmd, { "resume", target.id })
  end
  s.cli = true
  s.view:status("In Codex CLI")
  local function return_to_chat()
    s.cli = nil
    if s.client.closed then
      return
    end
    if target then
      s:load(target, {}, function(err)
        if err then
          s:failed(err)
        end
      end)
    else
      s.view:status("Ready · s for CLI history")
    end
  end
  local function launch()
    vim.cmd.tabnew()
    local buf = api.nvim_get_current_buf()
    local ok, job = pcall(vim.fn.jobstart, cmd, {
      term = true,
      cwd = s.cwd,
      on_exit = function(_, code)
        vim.schedule(function()
          if code == 0 and api.nvim_buf_is_valid(buf) then
            api.nvim_buf_delete(buf, { force = true })
          end
          return_to_chat()
        end)
      end,
    })
    if not ok or job <= 0 then
      return_to_chat()
      return ui.warn("Could not launch the Codex CLI.")
    end
    vim.cmd.startinsert()
  end
  if not target then
    return launch()
  end
  s.client:request("thread/unsubscribe", { threadId = target.id }, function(_, err)
    if err then
      s.cli = nil
      s.view:status("Ready")
      return ui.warn(err)
    end
    launch()
  end)
end
return M
