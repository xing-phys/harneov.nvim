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
command("CodexAsk", function(args)
  require("codex_math").ask(args.args)
end, { nargs = "*", desc = "Compose or send a Codex prompt" })
command("CodexStop", function()
  require("codex_math").stop()
end, { desc = "Interrupt the Codex turn" })
command("CodexReset", function()
  require("codex_math").reset()
end, { desc = "Discard the transcript and start another thread" })
