-- nvim --headless -u NONE -i NONE -l tests/quotes.lua
local api = vim.api
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
vim.cmd.runtime("plugin/codex_math.lua")
local codex = require("codex_native")
codex.setup({ cmd = { "python3", root .. "/tests/server.py" }, math = false, images = false })
vim.g.mapleader = " "
for _, map in ipairs(dofile("lazy.lua")[1].keys) do
  if map.mode == "x" then
    if map[1] == "<leader>aq" then
      assert(map[2] == ":CodexAsk<CR>")
    end
    vim.keymap.set(map.mode, map[1], map[2], { silent = map.silent })
  end
end

local src, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
api.nvim_buf_set_name(src, root .. "/notes/draft.typ")
vim.bo.filetype = "typst"
api.nvim_buf_set_lines(src, 0, -1, true, {
  "Not selected",
  "Thus αβ汉 becomes $x$.",
  "100% %{1+1} @README.md",
  "/plan",
})
vim.fn.setreg('"', "keep my register")
vim.cmd("normal 2G0wv2l aq")
local draft = api.nvim_get_current_buf()
local s = codex.open()
local v = s.view
assert(draft == v.draft and not v.passage and not s:readonly())
api.nvim_set_current_win(v.input)
local function contents(buf)
  return table.concat(api.nvim_buf_get_lines(buf or v.buf, 0, -1, true), "\n")
end
local function ready()
  assert(
    vim.wait(4000, function()
      return s.thread and not s.busy and not s.switching
    end, 10),
    contents()
  )
  assert(not s.client.closed, contents())
end
local function preview()
  return api.nvim_eval_statusline(vim.wo[v.input][0].winbar, { winid = v.input, use_winbar = true }).str
end
local function press(key)
  vim.fn.maparg(key, "n", false, true).callback()
end
local function choose(action, needle)
  vim.ui.select = function(items, opts, cb)
    for _, item in ipairs(items) do
      local label = opts.format_item(item)
      if vim.startswith(label, action) and label:find(needle, 1, true) then
        return cb(item)
      end
    end
    error("Missing context choice " .. action .. " " .. needle)
  end
  press("<C-g>")
end
ready()
assert(not s.has_turn and contents(draft) == "" and not contents():find("αβ汉"))
assert(preview():find("αβ汉") and vim.fn.getreg('"') == "keep my register")
local request = s.client.request
local sent
local function record(self, method, params, callback)
  if method == "turn/start" then
    sent = params
  end
  return request(self, method, params, callback)
end
s.client.request = record
local function quote(i)
  local part = sent.input[i].text:match("^%s*%[Neovim context%] (.+)$")
  return vim.json.decode(assert(part))
end

-- Annotate without editing the draft. Collect another excerpt on the same line.
api.nvim_buf_set_lines(draft, 0, -1, true, { "Compare these", "and explain." })
vim.ui.input = function(opts, cb)
  assert(opts.prompt:find("αβ汉"))
  cb("Check the notation")
end
choose("Annotate", "αβ汉")
assert(preview():find("Check the notation"))
vim.cmd("normal q")
api.nvim_set_current_win(win)
vim.cmd("normal 2G0f$v2l aq")
assert(contents(draft) == "Compare these\nand explain." and #s.attachments == 2)
assert(preview():find("$x$", 1, true))
api.nvim_buf_set_lines(src, 1, 2, true, { "Changed after quoting" })
press("<C-s>")
ready()
assert(#s.attachments == 0 and not v.passage and #sent.input == 3)
assert(sent.input[1].text == "Compare these\nand explain.")
assert(not sent.sandboxPolicy and not sent.approvalPolicy and not sent.outputSchema)
local first = quote(2)
assert(first.text == "αβ汉" and first.filetype == "typst" and first.note == "Check the notation")
assert(first.source == "notes/draft.typ · L2 (unsaved)", first.source)
assert(quote(3).text == "$x$" and not quote(3).note)
assert(contents():find("Check the notation") and not contents():find("Not selected"))
local joined = sent.input[1].text .. sent.input[2].text .. sent.input[3].text
local history = require("codex_native.history")
local user = { type = "userMessage", content = { { type = "text", text = joined } } }
history.load(nil, { turns = { { items = { user } } } }, function(messages)
  assert(#messages == 1 and messages[1].label == "You")
  assert(contents():find(messages[1].text, 1, true))
  assert(messages[1].text:find("Check the notation") and messages[1].text:find("$x$", 1, true))
end)
assert(history.title({ preview = joined }) == "Compare these and explain.")
codex.ask("follow up")
ready()
assert(#sent.input == 1 and sent.input[1].text == "follow up")

-- Quote a span of an older, multiline reply. No activity rows or headers leak.
local function older_reply()
  for i, line in ipairs(api.nvim_buf_get_lines(v.buf, 0, -1, false)) do
    if line == "π final 1 Compare these" then
      return i
    end
  end
  error(contents())
end
vim.cmd("normal " .. older_reply() .. "G03wvj0e\r")
assert(api.nvim_get_current_buf() == draft and #s.attachments == 1)
assert(s.attachments[1].body == "Compare these\nand", s.attachments[1].body)
assert(s.attachments[1].label:find("^Codex reply") and s.source == src)
assert(api.nvim_win_get_cursor(v.win)[1] ~= api.nvim_buf_line_count(v.buf))
assert(not vim.bo[v.buf].modifiable and vim.fn.getreg('"') == "keep my register")
vim.cmd("normal q")
api.nvim_set_current_win(win)
vim.cmd("normal 4GVk aq")
assert(#s.attachments == 2 and preview():find("100% %{1+1}", 1, true))
choose("Remove", "100%")
assert(#s.attachments == 1 and preview():find("Compare these and"))
api.nvim_buf_set_lines(draft, 0, -1, true, { "show tools" })
press("<CR>")
ready()
assert(quote(2).text == "Compare these\nand" and quote(2).filetype == "markdown")
assert(s.changes["main.jl"] and not sent.outputSchema)
assert(api.nvim_win_get_cursor(v.win)[1] == api.nvim_buf_line_count(v.buf))

-- Resuming preserves quote previews and notes without reattaching them.
local thread = s.thread
vim.cmd("CodexNew")
local other = codex.current()
assert(other ~= s)
api.nvim_buf_delete(v.buf, { force = true })
assert(vim.wait(4000, function()
  return other.thread
end))
codex.navigate(other, { id = thread, historyMode = "paginated" })
assert(vim.wait(4000, function()
  return codex.current() ~= other
end))
s = codex.current()
v = s.view
s.client.request = record
ready()
assert(s.thread == thread)
assert(#s.attachments == 0 and contents():find("Check the notation"))
assert(contents():find("Compare these and") and not contents():find("Neovim context"))
vim.cmd("normal " .. older_reply() .. "G0v aq")
draft = v.draft
assert(s.attachments[1].body == "π" and s.attachments[1].label:find("^Codex reply"))
vim.cmd("normal q")
api.nvim_set_current_win(win)
vim.cmd("3,4CodexAdd")
vim.cmd("CodexAsk /plan plan request")
ready()
assert(sent.sandboxPolicy.type == "readOnly" and sent.approvalPolicy == "never")
assert(#sent.input == 3 and quote(2).text == "π" and quote(3).text == "100% %{1+1} @README.md\n/plan")
vim.cmd("CodexAsk /default execute")
ready()
assert(#sent.input == 1 and sent.sandboxPolicy.type == "workspaceWrite")

-- Compose while another turn runs. A refused submit keeps the draft and quote.
codex.ask("wait")
assert(vim.wait(4000, function()
  return s.turn
end))
vim.cmd("normal " .. older_reply() .. "G0v\r")
api.nvim_buf_set_lines(draft, 0, -1, true, { "keep this draft" })
local notify, warning = vim.notify
vim.notify = function(message)
  warning = message
end
press("<C-s>")
vim.notify = notify
assert(warning:find("still working") and #s.attachments == 1 and contents(draft) == "keep this draft")
codex.stop()
ready()
choose("Clear", "all attachments")
assert(#s.attachments == 0 and vim.wo[v.input][0].winbar == "" and contents(draft) == "keep this draft")
vim.cmd("normal q")
api.nvim_buf_delete(v.buf, { force = true })
print("codex_native: file and conversation quotes passed")
