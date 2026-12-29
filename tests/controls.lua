-- nvim --headless -u NONE -i NONE -l tests/controls.lua
local api = vim.api
vim.env.CODEX_MATH_TEST_ERRORS = "1"
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/codex_math.lua")
local codex = require("codex_math")
codex.setup({
  cmd = { "python3", vim.fn.getcwd() .. "/tests/server.py" },
  layout = "buffer",
  math = false,
  images = false,
})
local selected, warnings
local function wait(f)
  assert(vim.wait(4000, f, 10), vim.fn.execute("messages"))
end
local function choose(run, match)
  selected = nil
  vim.ui.select = function(items, opts, callback)
    for _, item in ipairs(items) do
      if opts.format_item(item):find(match, 1, true) then
        selected = item
        callback(item)
        return
      end
    end
    error("Missing " .. match .. " in " .. opts.prompt)
  end
  vim.cmd(run)
  wait(function()
    return selected
  end)
end
local function bar()
  return api.nvim_eval_statusline(vim.wo.winbar, { use_winbar = true, maxwidth = 90 }).str
end
choose("CodexModel", "demo-beta")
local s = codex.open()
local function change_chat()
  wait(function()
    return codex.current() ~= s and codex.current().thread
  end)
  s = codex.current()
end
local function transcript()
  return table.concat(api.nvim_buf_get_lines(s.view.buf, 0, -1, false), "\n")
end
local function ready()
  wait(function()
    return not s.busy and not s.switching
  end)
  assert(not s.client.closed, transcript())
end
assert(bar():find("demo-beta", 1, true) and bar():find("low"), bar())
choose("normal e", "medium")
local first = s.thread
codex.ask("settings")
ready()
assert(transcript():find("demo-beta / medium", 1, true))
assert(bar():find("~72% context left", 1, true), bar())
choose("normal m", "demo-alpha")
assert(s.effort == "low" and not bar():find("left"))
choose("CodexEffort", "high")
local original = s
vim.cmd("normal n")
change_chat()
ready()
assert(first ~= s.thread and not transcript():find("settings"))
assert(s.effort == "high" and not s.remaining)
choose("normal s", "Oscillator discussion")
change_chat()
ready()
assert(s.thread == "cli-plot" and vim.b.codex_thread_id == s.thread)
assert(transcript():find("Explain damping.") and transcript():find("oscillation.png"))
assert(not transcript():find("OMIT LOG"))
codex.ask("follow up")
ready()
assert(transcript():find("final") and transcript():find("follow up"))
choose("CodexSessions", "Early notes")
change_chat()
ready()
assert(s.thread == "old" and transcript():find("Earlier answer"))
assert(not transcript():find("follow up"))
choose("CodexSessions", "settings")
change_chat()
ready()
assert(s == original and s.thread == first and s.model == "demo-alpha" and s.effort == "high")
local saved = transcript()
local notify = vim.notify
vim.notify = function(msg)
  warnings = msg
end
choose("CodexSessions", "History error")
wait(function()
  return warnings
end)
ready()
assert(warnings:find("History unavailable") and s.thread == first and transcript() == saved)
warnings = nil
choose("CodexSessions", "Desktop chat")
wait(function()
  return warnings
end)
assert(not codex.find(s.cwd, "shared"), "Failed resume blocked retry")
assert(warnings:find("Desktop chat is open in another app. Close it there to continue here.", 1, true))
assert(codex.current() == original and transcript() == saved)
choose("CodexSessions", "Desktop chat")
change_chat()
assert(s.thread == "shared")
choose("CodexSessions", "settings")
change_chat()
assert(s == original)
codex.ask("wait")
vim.cmd("CodexNew")
change_chat()
assert(original.busy and original.thread == first)
original:interrupt()
wait(function()
  return not original.busy
end)
ready()
vim.cmd("CodexAsk")
api.nvim_buf_set_lines(s.view.draft, 0, -1, false, { "keep me" })
vim.cmd("normal q")
local with_draft = s
vim.cmd("CodexNew")
change_chat()
assert(api.nvim_buf_get_lines(with_draft.view.draft, 0, 1, false)[1] == "keep me")
ready()
assert(s.thread ~= first and vim.bo.filetype == "codex_math")
vim.cmd("normal q")
assert(not vim.wo.winbar:find("demo"), vim.wo.winbar)
api.nvim_buf_set_lines(0, 0, -1, false, { "My original text" })
vim.cmd("1CodexRevise use New text")
ready()
assert(s.view.passage.proposal == "New text")
local manuscript = s
vim.cmd("CodexNew")
change_chat()
assert(manuscript.view.passage.proposal == "New text")
choose("CodexSessions", manuscript.thread:sub(-6))
change_chat()
assert(s == manuscript)
vim.cmd("CodexDismiss")
vim.cmd("CodexDismiss")
vim.cmd("CodexNew")
change_chat()
api.nvim_buf_delete(manuscript.view.buf, { force = true })
ready()
choose("CodexSessions", manuscript.thread:sub(-6))
change_chat()
ready()
assert(s.thread == manuscript.thread and not s.view.passage)
assert(transcript():find("My original text") and transcript():find("New text"))
assert(not transcript():find("manuscript editor") and not transcript():find("replacement"))
vim.notify = notify
api.nvim_buf_delete(s.view.buf, { force = true })
print("codex_math: controls and session history tests passed")
