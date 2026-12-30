if vim.g.loaded_harneov then
  return
end
vim.g.loaded_harneov = true

local command = vim.api.nvim_create_user_command
local layouts = { "vsplit", "split", "float", "buffer" }
command("Harneov", function(args)
  local layout = args.fargs[1]
  if layout and not vim.tbl_contains(layouts, layout) then
    return vim.notify("Choose " .. table.concat(layouts, ", "), vim.log.levels.ERROR)
  end
  require("harneov").open(layout)
end, {
  nargs = "?",
  complete = function()
    return layouts
  end,
  desc = "Open the Codex conversation",
})
command("HarneovHome", function(args)
  require("harneov").home(args.fargs[1])
end, { nargs = "?", complete = "dir", desc = "Browse projects and Codex conversations" })

command("HarneovPick", function()
  require("harneov").pick()
end, { desc = "Choose a recent or new Codex session in the current window" })

local function ask(revise)
  return function(args)
    local first = args.range > 0 and args.line1 or nil
    require("harneov").ask(args.args, revise, first, args.line2)
  end
end
command(
  "HarneovAsk",
  ask(false),
  { nargs = "*", range = true, desc = "Ask Codex about an optional selection" }
)
command(
  "HarneovRevise",
  ask(true),
  { nargs = "*", range = true, desc = "Propose a revision to selected text" }
)
command("HarneovApply", function()
  require("harneov").apply()
end, { desc = "Apply the proposed revision" })
command("HarneovDismiss", function()
  require("harneov").dismiss()
end, { desc = "Discard revision or detach passage" })

command("HarneovReset", function()
  require("harneov").reset()
end, { desc = "Discard the transcript and start another thread" })

command("HarneovAdd", function(args)
  require("harneov").selection(args.line1, args.line2)
end, { range = true, desc = "Attach selected text to the next general chat prompt" })

for name, description in pairs(require("harneov.catalog")) do
  local selection = name == "Side" or name == "Sides" or name == "Fork"
  command("Harneov" .. name, function(args)
    local native = require("harneov")
    if selection and args.range > 0 then
      return native.route_selection(name:lower(), args.line1, args.line2, args.args)
    end
    if name == "Stop" then
      return native.stop()
    end
    native.control(name:lower(), args.args)
  end, { nargs = "*", range = selection, desc = description })
end
