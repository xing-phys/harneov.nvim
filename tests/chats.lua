-- nvim --headless -u NONE -i NONE -l tests/chats.lua
local api = vim.api
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
vim.cmd.runtime("plugin/harneov.lua")
vim.g.mapleader = " "
for _, key in ipairs(dofile(root .. "/lazy.lua")[1].keys) do
  vim.keymap.set(key.mode or "n", key[1], key[2], { silent = true })
end
local codex = require("harneov")
codex.setup({
  cmd = { "python3", root .. "/tests/server.py" },
  layout = "buffer",
  math = false,
  images = false,
})
local function wait(fn)
  assert(vim.wait(4500, fn, 10), vim.fn.execute("messages"))
end
local function ready(s)
  wait(function()
    return s.thread and not s.busy and not s.switching
  end)
  assert(not s.client.closed)
end
local function changed(old)
  wait(function()
    return codex.current() and codex.current() ~= old
  end)
  local s = codex.current()
  ready(s)
  return s
end
local function text(s)
  return table.concat(api.nvim_buf_get_lines(s.view.buf, 0, -1, true), "\n")
end
local function pick(action, id, hidden)
  local listed
  vim.ui.select = function(items, _, cb)
    local match
    for _, row in ipairs(items) do
      assert(row.thread.id ~= hidden, "Side chat leaked into another list")
      if row.thread.id == id then
        assert(not match, "Duplicate entry")
        match = row
      end
    end
    listed = true
    cb(assert(match, id))
  end
  vim.cmd(action)
  wait(function()
    return listed
  end)
end
local main = codex.open()
codex.ask("early answer")
ready(main)
assert(vim.fn.expand("%:t") == "early answer")
codex.ask("later answer")
ready(main)
vim.cmd("HarneovRename Dynamics / α")
wait(function()
  return main.name == "Dynamics / α"
end)
assert(vim.fn.expand("%:t") == "Dynamics ∕ α")
-- Layout shortcuts must keep the same session and return to the previous split.
local original = text(main)
local function layout(key, expected)
  api.nvim_feedkeys(" a" .. key, "mx", false)
  assert(codex.current() == main and text(main) == original)
  if expected then
    assert(api.nvim_get_current_buf() == main.view.buf and main.view.layout == expected)
    assert((api.nvim_win_get_config(0).relative ~= "") == (expected == "float"))
  else
    assert(#vim.fn.win_findbuf(main.view.buf) == 0)
  end
end
layout("h", "split")
layout("f", "float")
layout("f", "split")
layout("v", "vsplit")
layout("f", "float")
layout("t", nil)
layout("t", "float")
layout("f", "vsplit")
layout("b", "buffer")
local row = vim.fn.search("π final 1 early answer", "w")
assert(row > 0)
vim.cmd("normal 03wvegS")
local side = changed(main)
local id = side.thread
assert(side.owner == main.thread and side.parent == main.thread and id ~= main.thread)
assert(main.view.win ~= side.view.win and api.nvim_win_is_valid(main.view.win))
assert(api.nvim_win_get_cursor(main.view.win)[1] == row)
assert(api.nvim_get_current_buf() == side.view.draft)
assert(#side.attachments == 1 and side.attachments[1].body == "early")
assert(not text(side):find("early answer") and not text(side):find("later answer"))
assert(#main.attachments == 0 and text(main) == original)
api.nvim_buf_set_lines(side.view.draft, 0, -1, false, { "side question" })
vim.fn.maparg("<C-s>", "n", false, true).callback()
ready(side)
assert(side.name == "side question" and text(side):find("side question"))
vim.cmd("normal gP")
assert(codex.current() == main and text(main) == original)
pick("HarneovSessions", main.thread, id)
pick("HarneovBranches", main.thread, id)
pick("normal S", id)
assert(codex.current() == side)
vim.cmd("normal gP")
api.nvim_buf_delete(side.view.buf, { force = true })
assert(side.client.closed and not main.client.closed)
pick("normal " .. row .. "G03wveS", id)
side = changed(main)
assert(side.thread == id and side.owner == main.thread and text(side):find("side question"))

assert(api.nvim_get_current_buf() == side.view.draft and side.attachments[1].body == "early")
api.nvim_buf_set_lines(side.view.draft, 0, -1, false, { "keep this draft" })
vim.cmd("normal q")
vim.cmd("normal gP")

-- File selections go through the last focused parent, even with its side open.
local file = api.nvim_create_buf(true, false)
api.nvim_buf_set_lines(file, 0, -1, false, { "selected remainder" })
api.nvim_set_current_buf(file)
vim.ui.select = function()
  error("A single open side chat should bypass the picker")
end
vim.cmd("normal 0ve aS")
wait(function()
  return api.nvim_get_current_buf() == side.view.draft
end)
assert(side.attachments[2].body == "selected" and #main.attachments == 0)
assert(api.nvim_get_current_line() == "keep this draft")
vim.cmd("normal q")
vim.cmd("normal gP")
api.nvim_set_current_buf(file)
vim.cmd("normal 0wve as")
local another = changed(main)
assert(another.owner == main.thread and another.thread ~= id)
assert(another.attachments[1].body == "remainder" and #main.attachments == 0)
vim.cmd("normal q")
vim.cmd("normal gP")
pick("normal " .. row .. "G04wveS", id)
assert(codex.current() == side and side.attachments[3].body == "answer")
vim.cmd("normal q")

-- Return to a parent even when its local buffer was deleted.
api.nvim_buf_delete(main.view.buf, { force = true })
vim.cmd("HarneovParent")
local restored = changed(side)
assert(restored.thread == main.thread and text(restored) == original)
main = restored
vim.cmd("normal " .. row .. "G0gF")
local branch = changed(main)
assert(branch.parent == main.thread and not branch.owner)
assert(text(branch):find("early answer") and not text(branch):find("later answer"))
vim.cmd("HarneovRename Dynamics / α")
wait(function()
  return branch.name == main.name
end)
assert(api.nvim_buf_get_name(main.view.buf) ~= api.nvim_buf_get_name(branch.view.buf))
pick("HarneovSessions", main.thread, id)
assert(codex.current() == main)
pick("HarneovBranches", branch.thread, id)
assert(codex.current() == branch)

-- Two busy conversations in the same project receive independent commands.
codex.ask("wait")
wait(function()
  return branch.turn
end)
vim.cmd("normal n")
local other = changed(branch)
codex.ask("wait")
wait(function()
  return other.turn
end)
assert(branch.busy and other.busy and other.turn ~= branch.turn)
vim.cmd("buffer " .. branch.view.buf)
vim.cmd("HarneovSteer only this branch")
ready(branch)
assert(text(branch):find("Steered: only this branch") and other.busy)
assert(not text(other):find("only this branch") and text(main) == original)
pick("HarneovSessions", other.thread, id)
vim.cmd("HarneovStop")
ready(other)
assert(other.view.state == "Stopped")
api.nvim_buf_delete(other.view.buf, { force = true })
assert(other.client.closed and not branch.client.closed)
vim.cmd("buffer " .. branch.view.buf)
codex.ask("continue the branch")
ready(branch)
assert(text(branch):find("continue the branch") and text(main) == original)

-- Explicit layouts leave the first chat visible. Approval prompts identify
-- their originating buffer even if the user is reading another conversation.
vim.cmd("HarneovNew vsplit")
other = changed(branch)
assert(other.view.layout == "vsplit" and api.nvim_win_get_buf(branch.view.win) == branch.view.buf)
local confirm, prompt = vim.fn.confirm
vim.fn.confirm = function(message)
  prompt = message
  return 1
end
branch:send("approval")
ready(branch)
vim.fn.confirm = confirm
assert(prompt:find("#" .. branch.view.buf, 1, true) and prompt:find(branch.name, 1, true))
assert(codex.current() == other and text(branch):find("Decision: decline"))
codex.ask("/new float")
local floating = changed(other)
assert(api.nvim_win_get_config(floating.view.win).relative == "editor")
vim.cmd("HarneovNew split")
local lower = changed(floating)
assert(lower.view.layout == "split" and api.nvim_win_is_valid(floating.view.win))
vim.cmd("HarneovReset")
local fresh = changed(lower)
assert(fresh ~= branch and lower.client.closed and not floating.client.closed)
fresh:send("wait")
api.nvim_buf_delete(fresh.view.buf, { force = true })
assert(fresh.client.closed)
branch:send("after close")
ready(branch)
assert(text(branch):find("after close") and not branch.client.closed)
print("harneov: concurrent chats, branches and attached conversations passed")
