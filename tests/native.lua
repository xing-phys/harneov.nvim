local api = vim.api
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
vim.cmd.runtime("plugin/codex_math.lua")
local c = require("codex_native")
assert(c == require("codex_math"))
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
vim.cmd.cd(tmp)
local function write(file, text)
  vim.fn.writefile({ text }, tmp .. "/" .. file)
end
write("main.jl", "x=1")
write("paper draft.md", "paper contents")
write("plot.png", "fake PNG")
write("hidden.txt", "must stay local")
vim.cmd.edit("main.jl")
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved fixture", "selected words" })
vim.diagnostic.set(
  api.nvim_create_namespace("test"),
  buf,
  { { lnum = 0, col = 0, message = "compiler warning", severity = 2 } }
)
vim.fn.setqflist({ { bufnr = buf, lnum = 1, text = "qf message" } })
c.setup({ cmd = { "python3", root .. "/tests/server.py" }, math = false, images = false })
local function wait(f)
  assert(vim.wait(4500, f, 10), vim.fn.execute("messages"))
end
local selected
vim.ui.select = function(items, opts, cb)
  if selected then
    for _, row in ipairs(items) do
      if opts.format_item(row):find(selected, 1, true) then
        selected = nil
        return cb(row)
      end
    end
    error("Choice not found: " .. selected)
  end
  cb(nil)
end
vim.cmd("2CodexAdd")
local s = c.open()
local v = s.view
local function change_chat()
  wait(function()
    return c.current() ~= s and c.current().thread
  end)
  s = c.current()
  v = s.view
end
local function text(b)
  return table.concat(api.nvim_buf_get_lines(b or v.buf, 0, -1, false), "\n")
end
local function ready()
  wait(function()
    return not s.busy and not s.switching
  end)
  assert(not s.client.closed, text())
end
wait(function()
  return s.thread
end)
local notices = {}
local notify = vim.notify
vim.notify = function(msg)
  table.insert(notices, msg)
end
write("invalid.txt", string.char(255))
vim.uv.fs_symlink(root .. "/README.md", tmp .. "/outside.md")
vim.cmd("CodexAttach invalid.txt")
vim.cmd("CodexAttach outside.md")
assert(#s.attachments == 1 and #notices == 2)
vim.notify = notify
vim.cmd("CodexBuffer")
vim.cmd("CodexDiagnostics")
vim.cmd("CodexQuickfix")
selected = "$paper"
vim.cmd("CodexSkills")
wait(function()
  return #s.attachments == 5
end)
vim.cmd('CodexAsk verify attachments @main.jl @plot.png @"paper draft.md" `@hidden.txt`')
ready()
assert(#s.attachments == 0)
local first = s.thread
c.ask("/plan plan request")
ready()
assert(s.mode == "plan" and vim.wo.winbar:find("PLAN"))
c.ask("/default execute")
ready()
assert(s.mode == "default")
vim.cmd("CodexRename Research questions")
wait(function()
  return s.name == "Research questions"
end)
c.ask("/fork")
change_chat()
assert(s.parent == first)
assert(text():find("plan request") and not text():find("compiler warning"))
local fork = s.thread
selected = "t1"
c.ask("/fork pick")
change_chat()
assert(s.parent == fork)
assert(not text():find("plan request"))
selected = "Research questions"
c.ask("/branches")
change_chat()
assert(s.thread == first)
c.ask("/compact")
ready()
assert(v.state == "Compacted" and not s.remaining)
c.ask("/review")
ready()
assert(select(2, text():gsub("Check units%.", "")) == 1)
c.ask("wait")
wait(function()
  return s.turn
end)
c.ask("/steer check boundary")
ready()
assert(text():find("Steered: check boundary"))
c.ask("show tools")
ready()
assert(#s.order == 5 and s.logs.cmd.body == "all passed" and s.changes["main.jl"])
assert(v.tools[s.logs.cmd.row] == s.logs.cmd)
api.nvim_win_set_cursor(v.win, { s.logs.cmd.row, 0 })
vim.cmd("normal \r")
assert(text(s.panel.buf):find("all passed"))
s.panel.close()
for command, expect in pairs({
  steps = "Derive",
  agents = "Checked units",
  tools = "julia test",
  diff = "main.jl",
  status = "Tokens",
  limits = "25%",
  mcp = "lookup",
}) do
  c.ask("/" .. command)
  wait(function()
    return s.panel and s.panel.valid()
  end)
  assert(text(s.panel.buf):find(expect, 1, true), text(s.panel.buf))
  assert(not text(s.panel.buf):find("internal fixture"))
  s.panel.close()
end
c.ask("/agents")
vim.cmd("normal \r")
vim.cmd("normal r")
wait(function()
  return text(s.panel.buf):find("Child verified units")
end)
s.panel.close()
assert(text(buf) == "unsaved fixture\nselected words")
c.ask("/changes")
assert(vim.fn.getqflist()[1].bufnr == buf)
vim.cmd.cclose()
c.open()
c.ask("//literal")
ready()
assert(text():find("/literal"))
local id = s.thread
local old_buf = v.buf
vim.cmd("CodexNew")
change_chat()
ready()
assert(#s.order == 0 and not next(v.tools))
api.nvim_buf_delete(old_buf, { force = true })
selected = id:sub(-6)
vim.cmd.CodexSessions()
change_chat()
ready()
assert(s.thread == id)
assert(#s.order == 5 and s.logs.cmd.body == "all passed")
assert(not text():find("all passed"))
local requests = require("codex_native.requests")
local confirm = vim.fn.confirm
local calls = 0
vim.fn.confirm = function(_, _, default)
  calls = calls + 1
  assert(default == 1)
  return 2
end
local response
local function grant()
  requests.handle(
    s,
    "item/permissions/requestApproval",
    { threadId = s.thread, permissions = { network = { enabled = true } } },
    function(result)
      response = result
    end
  )
end
c.ask("/permissions read")
vim.notify = function() end
grant()
assert(calls == 0 and next(response.permissions) == nil)
c.ask("/permissions default")
grant()
assert(calls == 1 and response.permissions.network.enabled and response.scope == "turn")
vim.fn.confirm = confirm
vim.notify = notify
api.nvim_buf_delete(v.buf, { force = true })
vim.cmd.cd(root)
vim.fn.delete(tmp, "rf")
print("codex_native: workflow tests passed")
