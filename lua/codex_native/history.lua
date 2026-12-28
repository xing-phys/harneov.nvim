-- Rebuild a transcript from Codex history. Only display data is recovered:
-- an old proposed edit must never become an actionable buffer selection.
local activity = require("codex_native.activity")
local context = require("codex_native.context")
local M = {}

function M.title(thread)
  local title = thread.name or thread.preview or ""
  title = title:match("^(.-)\n\n%[Neovim context%] ") or title
  title = title:match("Author's request:\n(.+)") or title
  if title:find("^Act as a scientific manuscript editor%.") then
    title = "Manuscript discussion"
  end
  title = vim.trim(title:gsub("%s+", " "):gsub("%c", ""))
  return title ~= "" and title or "Untitled conversation"
end

local function unpack_prompt(text)
  if not text:find("^Act as a scientific manuscript editor%.") then
    return
  end
  local quote, request = text:match("Selected manuscript %(JSON%): ([^\n]+)\n\nAuthor's request:\n(.*)$")
  if not quote then
    return
  end
  local ok, p = pcall(vim.json.decode, quote)
  if ok and type(p) == "table" and type(p.text) == "string" and type(p.source) == "string" then
    return p, request, text:find("Propose a replacement for the exact selection", 1, true) ~= nil
  end
end

local function transcript()
  local messages = {}
  local previous, revising, turn
  local function add(label, text)
    if type(text) == "string" and text ~= "" then
      table.insert(messages, { label = label, text = text, turn = turn })
    end
  end
  -- Saved user messages can contain separate input parts or a single string
  -- joining the prompt and snapshots. A snapshot is one line of JSON.
  local function read_text(text, quotes)
    local marker = "[Neovim context] "
    if vim.startswith(text, marker) then
      text = "\n\n" .. text
    end
    local chunks = vim.split(text, "\n\n" .. marker, { plain = true })
    local visible = chunks[1]
    for i = 2, #chunks do
      local ok, ctx = pcall(vim.json.decode, chunks[i])
      if not ok or type(ctx) ~= "table" or type(ctx.source) ~= "string" then
        visible = visible .. "\n\n" .. marker .. chunks[i]
      elseif ctx.quote == true and type(ctx.text) == "string" then
        table.insert(quotes, ctx)
      else
        add("Context", ctx.source)
      end
    end
    return visible
  end
  local function consume(item, turn_id)
    turn = turn_id
    if item.type == "userMessage" then
      local parts, quotes = {}, {}
      for _, part in ipairs(item.content or {}) do
        if part.type == "text" then
          local visible = read_text(part.text, quotes)
          if visible ~= "" then
            table.insert(parts, visible)
          end
        elseif part.type == "skill" then
          add("Skill", part.name)
        elseif part.type == "localImage" or part.type == "image" then
          table.insert(parts, "[Image attachment]")
        end
      end
      local text = table.concat(parts, "\n")
      local p, prompt, revision = unpack_prompt(text)
      if p and not vim.deep_equal(p, previous) then
        add("Selection · " .. p.source, p.text)
      end
      previous, revising = p, revision
      add(revision and "Revision request" or "You", context.with_quotes(prompt or text, quotes))
    elseif item.type == "agentMessage" or item.type == "plan" then
      if revising and item.type == "agentMessage" then
        local ok, obj = pcall(vim.json.decode, item.text)
        if ok and type(obj) == "table" and type(obj.replacement) == "string" then
          return add("Suggested wording · history", obj.replacement)
        end
      end
      local last = messages[#messages]
      if not (last and last.label == "Review" and last.text == item.text) then
        add("Codex", item.text)
      end
    elseif item.type == "imageGeneration" and item.savedPath then
      add("Image", "![Generated image](<" .. item.savedPath .. ">)")
    elseif item.type == "exitedReviewMode" then
      add("Review", item.review)
    elseif activity.record(item) then
      table.insert(messages, { tool = item })
    end
  end
  return messages, consume
end

function M.load(client, thread, done)
  local messages, consume = transcript()
  if thread.historyMode ~= "paginated" then
    for _, turn in ipairs(thread.turns or {}) do
      for _, item in ipairs(turn.items or {}) do
        consume(item, turn.id)
      end
    end
    return done(messages)
  end
  -- Discard tool output page by page rather than retaining entire command logs.
  local function page(cursor)
    client:request("thread/items/list", {
      threadId = thread.id,
      sortDirection = "asc",
      limit = 100,
      cursor = cursor,
    }, function(result, err)
      if err or not (result and result.data) then
        return done(nil, err or "Cannot load Codex history")
      end
      for _, entry in ipairs(result.data) do
        consume(entry.item, entry.turnId)
      end
      if result.nextCursor then
        return page(result.nextCursor)
      end
      done(messages)
    end)
  end
  page()
end

return M
