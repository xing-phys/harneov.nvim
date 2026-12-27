if vim.g.loaded_codex_math then
  return
end
vim.g.loaded_codex_math = true

local command = vim.api.nvim_create_user_command
local layouts = { "vsplit", "split", "float", "buffer" }
command("Codex", function(args)
  local layout = args.fargs[1]
  if layout and not vim.tbl_contains(layouts, layout) then
    return vim.notify("Choose " .. table.concat(layouts, ", "), vim.log.levels.ERROR)
  end
  require("codex_math").open(layout)
end, {
  nargs = "?",
  complete = function()
    return layouts
  end,
  desc = "Open the Codex conversation",
})
local function ask(revise)
  return function(args)
    local first = args.range > 0 and args.line1 or nil
    require("codex_math").ask(args.args, revise, first, args.line2)
  end
end
command(
  "CodexAsk",
  ask(false),
  { nargs = "*", range = true, desc = "Ask Codex about an optional selection" }
)
command(
  "CodexRevise",
  ask(true),
  { nargs = "*", range = true, desc = "Propose a revision to selected text" }
)
command("CodexApply", function()
  require("codex_math").apply()
end, { desc = "Apply the proposed revision" })
command("CodexDismiss", function()
  require("codex_math").dismiss()
end, { desc = "Discard revision or detach passage" })
command("CodexStop", function()
  require("codex_math").stop()
end, { desc = "Interrupt the Codex turn" })
command("CodexReset", function()
  require("codex_math").reset()
end, { desc = "Discard the transcript and start another thread" })

for command_name, action in pairs({
  CodexModel = "model",
  CodexEffort = "effort",
  CodexSessions = "sessions",
  CodexNew = "new",
}) do
  command(command_name, function()
    require("codex_math").control(action)
  end, { desc = "Codex " .. action })
end
