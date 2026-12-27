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
vim.cmd("normal n")
ready()
assert(first ~= s.thread and not transcript():find("settings"))
assert(s.effort == "high" and not s.remaining)
choose("normal s", "Oscillator discussion")
ready()
assert(s.thread == "cli-plot" and vim.b.codex_thread_id == s.thread)
assert(transcript():find("Explain damping.") and transcript():find("oscillation.png"))
assert(not transcript():find("OMIT LOG"))
codex.ask("follow up")
ready()
assert(transcript():find("final") and transcript():find("follow up"))
choose("CodexSessions", "Early notes")
ready()
assert(s.thread == "old" and transcript():find("Earlier answer"))
assert(not transcript():find("follow up"))
choose("CodexSessions", "settings")
ready()
assert(s.thread == first and s.model == "demo-beta" and s.effort == "medium")
local saved = transcript()
local notify = vim.notify
vim.notify = function(msg)
  warnings = msg
end
choose("CodexSessions", "History error")
ready()
assert(warnings:find("History unavailable") and s.thread == first and transcript() == saved)
codex.ask("wait")
vim.cmd("CodexNew")
assert(warnings:find("finish") and s.thread == first)
codex.stop()
ready()
vim.cmd("CodexAsk")
api.nvim_buf_set_lines(s.view.draft, 0, -1, false, { "keep me" })
vim.cmd("normal q")
vim.cmd("CodexNew")
assert(warnings:find("draft") and s.thread == first)
api.nvim_buf_set_lines(s.view.draft, 0, -1, false, { "" })
vim.cmd("CodexNew")
ready()
assert(s.thread ~= first and vim.bo.filetype == "codex_math")
vim.cmd("normal q")
assert(not vim.wo.winbar:find("demo"), vim.wo.winbar)
api.nvim_buf_set_lines(0, 0, -1, false, { "My original text" })
vim.cmd("1CodexRevise use New text")
ready()
assert(s.view.passage.proposal == "New text")
local manuscript = s.thread
vim.cmd("CodexNew")
assert(warnings:find("passage") and s.thread == manuscript)
vim.cmd("CodexDismiss")
vim.cmd("CodexDismiss")
vim.cmd("CodexNew")
ready()
choose("CodexSessions", manuscript:sub(-6))
ready()
assert(s.thread == manuscript and not s.view.passage)
assert(transcript():find("My original text") and transcript():find("New text"))
assert(not transcript():find("manuscript editor") and not transcript():find("replacement"))
vim.notify = notify
api.nvim_buf_delete(s.view.buf, { force = true })
print("codex_math: controls and session history tests passed")
