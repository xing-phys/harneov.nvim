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
  require("codex_native").open(layout)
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
    require("codex_native").ask(args.args, revise, first, args.line2)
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
  require("codex_native").apply()
end, { desc = "Apply the proposed revision" })
command("CodexDismiss", function()
  require("codex_native").dismiss()
end, { desc = "Discard revision or detach passage" })

command("CodexReset", function()
  require("codex_native").reset()
end, { desc = "Discard the transcript and start another thread" })

command("CodexAdd", function(args)
  require("codex_native").selection(args.line1, args.line2)
end, { range = true, desc = "Attach selected text to the next general chat prompt" })

for name, description in pairs(require("codex_native.catalog")) do
  local selection = name == "Side" or name == "Sides" or name == "Fork"
  command("Codex" .. name, function(args)
    local native = require("codex_native")
    if selection and args.range > 0 then
      return native.route_selection(name:lower(), args.line1, args.line2, args.args)
    end
    if name == "Stop" then
      return native.stop()
    end
    native.control(name:lower(), args.args)
  end, { nargs = "*", range = selection, desc = description })
end
