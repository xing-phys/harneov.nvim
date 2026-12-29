# codex-native.nvim

Run Codex from a Neovim buffer. Quote part of a file or an earlier answer,
ask a follow-up, plan a change, inspect commands, compare patches and fork
a conversation to explore a different approach. Move the chat between
splits, a float and your editing window without starting over.

This independent frontend uses the local
[Codex app server](https://developers.openai.com/codex/app-server/) over stdio
and shares the CLI's sign-in, project settings and session history. Tested
with codex-cli 0.180.0 and Neovim 0.13 on Linux.

**Upgrading from codex-math.nvim** · Keep your existing local spec and
restart Neovim. The old `require("codex_math")` entry point, chat filetype
and commands still work. Visual **Space a q** now opens ordinary chat.

## Quick start

| Action | LazyVim keys | Command |
| --- | --- | --- |
| Focus the most recent chat in the current directory | `Space a c` | `:Codex` |
| Show or hide the current chat | `Space a t` | `q` in chat hides it |
| Switch between a float and the last split | `Space a f` | `:Codex float` opens a float |
| Move chat to the right or below | `Space a v` / `Space a h` | `:Codex vsplit` / `:Codex split` |
| Use the current window | `Space a b` | `:Codex buffer` |
| Compose a prompt | `Space a q` | `:CodexAsk` |
| Resume a saved chat | `Space a s` | `:CodexSessions` |
| Inspect the latest patch | `Space a d` | `:CodexDiff` |
| Choose permissions | `Space a p` | `:CodexPermissions` |
| Start another chat | `Space a n` or `n` in chat | `:CodexNew` |
| Start a chat in a second pane | | `:CodexNew vsplit` |
| Search native actions | `Space a m` or `?` in chat | `:CodexMenu` |
| Ask with selected text from a file or chat | Visual `Space a q` | `:CodexAsk` |
| Quote an earlier reply in chat | Visual `Enter` | `:CodexAsk` |
| Quote in a new side chat | Visual `Space a s` or `gS` in chat | `:CodexSide` |
| Quote in an existing side chat | Visual `Space a S` or `S` in chat | `:CodexSides` |
| Browse this conversation's side chats | `S` in chat | `:CodexSides` |
| Return to the parent chat | `gP` in chat | `:CodexParent` |
| Annotate or remove a quote | `Ctrl-G` in the composer | `:CodexContext` |

With which-key installed, pause after **Space a** for the **AI agents** menu.
The **❯_** entry opens Codex. Switching layouts keeps the conversation and
draft. From a split, **Space a f** remembers its orientation for the return trip.

Press **i** in chat to compose and **Ctrl-S** to send. **Ctrl-P** opens
the action menu, **Ctrl-F** picks a project file and **Ctrl-B** picks an
open buffer. For example, in a project with Julia code and a figure, try

```text
/plan Compare @src/evolution.jl with @figures/diffusion.png.
Which numerical checks would distinguish diffusion from a finite-size effect?
```

Read the plan, then send `/default Implement only the first check.` Watch
activity with **t** and inspect the patch with **d**. Use **f** to branch
the conversation. A fork shares the same working directory and files.

## Try the rendering demo

With the dependencies below already installed through lazy.nvim, run this from
the checkout in Ghostty or Kitty.

```sh
nvim -n -i NONE -u tests/demo.lua
```

The demo uses Python 3 to simulate a streamed answer. It never starts Codex.
Look for four equations, a Markdown table, a diagram, a local link and a
footnote. Send `show tools` to explore simulated activity and a patch. To preview a plot too, put a PNG named `oscillation.png`
in the checkout. That fixture is optional and is not distributed. Exit with
`:qa` and use a normal Neovim session for real conversations.

## Install in LazyVim

- Use Neovim 0.11 or newer. Install the Codex CLI on the machine running
  Neovim and run `codex login` if needed. Verify with `codex login status`.
- Install the **0.2.4** math-conceal render service. The spec assumes
  `typst-concealer-service` is on PATH or built in the dependency checkout.
  If needed, after installing dependencies, build it with
  `cargo build --release --manifest-path ~/.local/share/nvim/lazy/math-conceal.nvim/service/Cargo.toml`.
  MiTeX may need to download its Typst package on first use.
- Install the `markdown`, `markdown_inline` and `latex` Tree-sitter parsers.
  The spec requests them through nvim-treesitter. Install ImageMagick for
  image conversion. Use a terminal with Kitty graphics support.
- For the file picker install ripgrep. For Mermaid diagrams install Node.js
  and run `npm ci --ignore-scripts` in this checkout. The optional renderer
  runs locally without a browser or diagram service.

Create `~/.config/nvim/lua/plugins/codex-native.lua` with the following line
if the plugin is not already configured.
Adjust the checkout path as needed.

```lua
return dofile(vim.fn.expand("~/Documents/neovim/lazy.lua"))
```

Restart Neovim. Use `:Lazy install` if dependencies are missing.
Run `:Codex` in the project directory. The plugin uses the effective
working directory (`:pwd`, including `:lcd` and `:tcd`) when opening a
conversation. It does not automatically send the current file or selection.
Codex can access the project according to its own configuration.

### SSH

Run both Neovim and Codex on the remote host. Snacks can transmit image
data over SSH. **For equations**, the stock math-conceal 0.2.4 terminal
transport sends a file path that a remote terminal cannot read. Keep your
existing direct-transfer override at
`~/.config/nvim/lua/math-conceal/image/terminal.lua` (`t=d`) when using SSH.
This repository does not replace that module. If terminal detection times out
over SSH in Ghostty, try `SNACKS_GHOSTTY=1 nvim`.

## Files, tools and slash commands

Submit a slash command in the composer or use `:CodexAsk /command`.
Submit `/` or `/help` to browse the menu. Unknown commands stay local.
Use `//` for a literal leading slash.

### Ask about selected text

1. Use **v** for a phrase or **V** for whole lines in a file or a Codex
   conversation. You can select across paragraphs or drag with the mouse
   when Neovim mouse support is enabled.
2. Press **Space a q** (or **Enter** in a chat selection). The composer
   opens with a quote preview above your draft. You can also type
   `:CodexAsk` in Visual mode, keeping the automatic `'<,'>` range.
3. Type your request and press **Ctrl-S**. For example, select a conclusion
   and ask “Do these data support diffusion?” Or select a sentence in an
   earlier answer and ask “Use this explanation to update the final paragraph
   of `paper.typ`.”

With the supplied LazyVim mappings, choose a destination while text is selected.

| Destination | Chat history | File |
| --- | --- | --- |
| Current chat | `Enter` or `Space a q` | `Space a q` |
| New side chat | `gS` or `Space a s` | `Space a s` |
| Existing side chat | `S` or `Space a S` | `Space a S` |

For file selections, focus the intended parent chat in the same working
directory before returning to the file. If the parent has exactly one open
side chat, Visual **S** or **Space a S** adds the quote directly to its draft.
Hidden buffers count as open. Otherwise you can choose from the side-chat
picker. Normal-mode **S** always browses side chats.
A new side chat inherits context through the selected completed reply.
For file selections or text outside a single completed reply, it inherits
through the latest completed turn.

**Ctrl-G** lets you add a note to an individual quote, edit an existing note,
or remove an attachment. To collect several quotes, press **Esc** then **q**
to set the draft aside and select another passage. The composer shows the
latest quote and a count of other attachments. Use `:CodexAdd` with a range
to queue text without opening the composer.

Quotes go with the next message only. The plugin sends the exact selected
text, even if the preview is shortened. File quotes include the path, line
range, filetype and an unsaved marker when applicable. Chat quotes use the
underlying Markdown, including LaTeX. Selecting text leaves your registers
alone. Rectangular selections are unsupported.

Codex receives your request as an ordinary chat message. It can answer, use
tools or edit files within the current permissions. Plan mode and explicit
read-only settings still apply. A quote captures the text at selection time.
Save local edits before asking Codex to change the file on disk. The plugin
never saves a buffer or reloads a modified buffer when you quote it.

### Add context to the next prompt

| Composer | Ex command | Context |
| --- | --- | --- |
| `/attach [path]` | `:CodexAttach` | Project file or image |
| `/buffer` | `:CodexBuffer` | Source buffer used to open the chat |
| `/buffers` | `:CodexBuffers` | Chosen open buffer |
| `/diagnostics` | `:CodexDiagnostics` | Source diagnostics with positions |
| `/quickfix` | `:CodexQuickfix` | Quickfix entries |
| `/skills` | `:CodexSkills` | A skill discovered by Codex |
| `/context` | `:CodexContext` | Annotate quotes or remove attachments |

In the composer, type `@no` and press **Tab** to complete `@note.typ` and
include the file when you send. For a plain filename, type `no` and press
**Tab** without the `@`. Plain text never opens the menu automatically.
With the menu open, use **Ctrl-N** and **Ctrl-P** (or **Shift-Tab** for
previous) to browse, **Tab** to accept, and **Esc** to cancel. Accept a
directory to continue inside it. Paths with spaces are quoted automatically.

Completion starts in the chat directory. Direct matches include ignored local
files and list files before directories. If a bare filename prefix has no
direct matches, ripgrep supplies fuzzy matches from the project using its
normal ignore rules.

Attachments are queued locally until you send the next message. Use
`@main.tex` or `@"plots/run 1.png"` to include existing files directly
in a prompt. The plugin reads loaded buffers in preference to disk. Mentions
in code fences or inline backticks stay literal. Unquoted paths must contain
a dot or slash. Use quotes for extensionless names.

Paths must resolve inside the session directory. The file picker respects
ripgrep's ignore rules. Use an explicit path for ignored files. The buffer
picker can explicitly attach open files elsewhere. Review your context
before submitting sensitive material. The combined snapshot limit is 256 KiB.
PNG, JPEG, WebP and GIF files up to 10 MiB each use the local image input
type. Actual image support varies by model.

### Agent controls

| Chat key | Composer | Ex command | Effect |
| --- | --- | --- | --- |
| | `/plan [request]` | `:CodexPlan` | Enter read-only Plan mode |
| | `/default [request]` | `:CodexDefault` | Leave Plan mode |
| `p` | `/steps` | `:CodexSteps` | Watch the reported checklist |
| | `/steer guidance` | `:CodexSteer` | Guide a running general turn |
| `Ctrl-C` | `/stop` | `:CodexStop` | Interrupt |
| `t` | `/tools` | `:CodexTools` | Inspect activity and output |
| | `/agents` | `:CodexAgents` | Monitor child agents |
| `d` | `/diff` | `:CodexDiff` | Inspect the current or latest patch |
| | `/changes` | `:CodexChanges` | Open changed files in quickfix |
| | `/compare [path]` | `:CodexCompare` | Compare a file with Git HEAD in a diff tab |
| | `/review [instructions]` | `:CodexReview` | Review uncommitted changes or a custom target |
| | `/mcp` | `:CodexMCP` | List servers, authentication and tools |
| | `/permissions` | `:CodexPermissions` | Choose a policy for later prompts |

Press **Enter** on an activity row to inspect it. **Backspace** returns
to the list and **q** closes the panel. Details keep the most recent 64 KiB
of tool output. Only public reasoning summaries are shown. In Agents press
**Enter** for details and **r** for available child messages. In Diff press
**Enter** below a patch header to open the file. Compare includes all edits
relative to HEAD, including your own unsaved work. Clean buffers with
`autoread` follow reported patches. Modified buffers are never forcibly
reloaded.

## Conversations as buffers

Each conversation has its own listed buffer, named after the chat. A unique
`codex://` prefix keeps duplicate titles distinct. Use `:ls`, `:buffer` or
your usual buffer picker. Rename the chat with `:CodexRename` to update its
buffer name too. Side chat names start with **↳**.

Press **n** to start another chat in the same pane. The previous chat keeps
its draft, quotes, model settings, activity and any running turn. Use
`:CodexNew vsplit`, `:CodexNew split` or `:CodexNew float` to see two chats
at once. From a file, `:Codex` and Visual **Space a q** target the chat you
most recently focused in that directory. Focus the intended chat before
returning to the file to make a selection.

### Follow-ups, side chats and branches

Select text within a completed reply with **v** or **V**, then choose where
to continue.

| Visual key | Where your next message goes |
| --- | --- |
| **Enter** | The current chat, with the selection quoted |
| **gS** | A side chat owned by this conversation, with the selection quoted |
| **S** | Choose an existing side chat to receive the quote |
| **gF** | An independent branch through this reply, with the selection quoted |

A **side chat** inherits context through the chosen reply and displays its
own messages. It opens in a split when space permits. Use **gP** to return
to its parent, then **S** there to reopen it, even after closing its buffer.
Only the parent lists it in Codex. An open side chat still appears in
Neovim's buffer picker. Codex requires local paginated history for attached
chats. New chats request this format. Older legacy sessions support branches.

A **branch** starts with a copy of the transcript through the chosen turn
and has its own entry in **s** and **b**. You can continue it independently,
create side chats under it, or use **gP** to revisit its origin.

Neither operation adds messages to the original conversation. **All chats
in the same directory share files.** Changes on disk are visible to other
chats, so avoid concurrent edits to the same file. Approval prompts identify
the requesting chat by its buffer number and title.

## Models, reasoning effort and saved sessions

Inside the chat, press a key in Normal mode or run the corresponding command
from your editor. Type to filter the Snacks picker and press **Enter** to
select. A dot marks the current choice.

| Key | Command | Action |
| --- | --- | --- |
| **m** | `:CodexModel` | Choose a model from the connected Codex server |
| **e** | `:CodexEffort` | Choose a reasoning effort supported by that model |
| **s** | `:CodexSessions` | Focus an open chat or resume a saved chat for this directory |
| **n** | `:CodexNew` | Start a fresh thread using the configured defaults |

Use `/model`, `/effort`, `/sessions` and `/new` for the same pickers
and actions from the composer.

| Chat key | Composer | Ex command | Effect |
| --- | --- | --- | --- |
| `f` | `/fork` | `:CodexFork` | Branch from the latest completed turn |
| `gF` | `/fork here` | `:CodexFork here` | Branch through the reply under the cursor |
| | `/fork pick` | `:CodexFork pick` | Branch through a chosen completed turn |
| `b` | `/branches` | `:CodexBranches` | Browse the conversation tree |
| `gS` | `/side [question]` | `:CodexSide` | Start a side chat from the latest completed turn |
| `S` | `/sides` | `:CodexSides` | Browse this chat's side chats |
| `gP` | `/parent` | `:CodexParent` | Focus or reopen the parent |
| | `/rename My title` | `:CodexRename` | Rename the current thread |
| | `/status` | `:CodexStatus` | Inspect ID, policy and token counts |
| | `/limits` | `:CodexLimits` | Inspect account limits and resets |
| | `/compact` | `:CodexCompact` | Ask Codex to compact the context |
| | `/cli` | `:CodexCLI` | Hand off to the official terminal UI |

The top bar shows the model, effort and last six characters of the thread ID.
Once Codex reports context usage, the bar estimates the percentage left from
the latest token count and the model's reported context window. This measures
conversation space, not account quota. The estimate disappears on a model or
thread change until Codex provides a new reading.

Changes to model and effort apply from the next prompt in this conversation.
Switching models preserves your effort if supported, otherwise the plugin
uses the new model's default. These controls never edit `~/.codex/config.toml`.

### Continue a conversation across Neovim and the CLI

Open Neovim in the same working directory and run `:CodexSessions`. The
picker shows open conversations first, then saved interactive sessions from
the current Codex account on this host. Search by title, date, source or short ID. Select
a session to restore its messages, math and local image previews, then press
**i** to continue. You can quote a restored answer with Visual **Enter**.
Quotes and notes in the transcript stay with their original messages.

Only one app can write to a conversation at a time. Switching chats in the
desktop app may leave the previous chat open. If Neovim reports that the
chat is open elsewhere, close it there or quit the desktop app, then press
**s** in Neovim and select the chat again.

Use `:CodexCLI` to release the native subscription and run `codex resume`
in a terminal tab. Exit the CLI normally to reload the native transcript.
From an empty conversation the command starts the CLI independently.
Use **s** afterwards to pick the saved session. Handoff requires the
standard local command, normal mode and default policy. The CLI handles
its own trust and authentication prompts.

For a separate terminal, use `:echo b:codex_thread_id` in the chat to get
its full ID. After the turn finishes, use `codex resume <thread-id>` from
the same directory and Codex home. Finish in one client before switching
to the other. Open chats do not live-sync across clients.

Before CLI handoff, finish or interrupt the current turn, then send or clear
your draft and attachments. If a history request fails, the previous
conversation stays open. Use `:CodexReset` to discard the current chat's
local state and start a new thread.

### Existing manuscript commands

The former Visual **Space a a** and **Space a r** shortcuts and chat
**r**, **a**, **x** mappings have been retired. For a reviewable replacement
in an unsaved buffer, explicitly run `:CodexRevise` on a file selection.
Only this command requests a structured, read-only proposal. Review the
wording, then use `:CodexApply` for one undoable buffer edit or
`:CodexDismiss` to discard it. Run `:CodexDismiss` again to release the
highlight before CLI handoff. Applying fails if the original text
changed or its buffer closed. Ordinary chat never resends the highlighted
passage automatically.

## General chat

| Command | Action |
| --- | --- |
| `:Codex` | Open or focus the session, initially in a vertical split |
| `:Codex split` or `:Codex vsplit` | Move it below or to the right |
| `:Codex float` | Move it into a centered floating window |
| `:Codex buffer` | Show it like a file in the current window |
| `:CodexAsk` | Open the multiline composer |
| `:CodexAsk Explain the dispersion relation` | Send a single prompt |
| `:CodexStop` | Interrupt the active turn |
| `:CodexReset` | Discard the local transcript and draft and start a fresh thread |

Press **i** or **Enter** in the transcript to compose. In Insert mode,
**Enter** inserts a newline. Send with **Ctrl-S** or **Esc** then **Enter**.
Use **Esc** then **q** to put the draft aside. Reopen the composer to continue.

In the transcript, **Ctrl-C** interrupts generation and **q** hides the chat.
Scroll up to read history and press **G** to follow the latest reply.
Use `:ls` and `:buffer` or a buffer picker to find the listed `codex://` buffer.

**q** hides the window and leaves the chat running. Use **`:bd`** in the
transcript to close its local session and discard its draft and attachments.
Other conversation buffers stay open. Chats in one directory share an
app-server process, which exits when the last chat closes. Saved Codex
history survives closing or resetting a buffer. Use **s** to resume after
restarting Neovim.

### Rich replies

**gf** follows a project file link, `file.jl:42:3` location or footnote.
**gx** opens a web link. Double-click a link or activity row to inspect it.
Press **yc** inside a code fence to copy its contents to the unnamed register.

The Lazy spec installs [render-markdown.nvim](https://github.com/MeanderingProgrammer/render-markdown.nvim)
for Markdown files and chat. The chat style uses your colorscheme for headings,
lists, quotes, code blocks and bordered tables. Run `:RenderMarkdown buf_toggle`
in chat to toggle these decorations. The composer stays plain text. Without
the renderer, Codex uses Tree-sitter highlighting and its own table padding.
Mermaid diagrams use the local renderer and keep their source available.

[math-conceal.nvim](https://github.com/pxwg/math-conceal.nvim) renders
equations while text arrives. [Snacks Image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md)
places figures in completed messages. The chat disables render-markdown’s
LaTeX conversion and uses explicit Snacks placements so each figure appears
only once. The underlying Markdown remains available for copying and quoting.

Try this prompt in a directory containing a plot.

```text
Explain damped oscillations using inline LaTeX and a displayed equation.
Include the plot in your reply using ![Oscillation](oscillation.png).
```

The included spec enables `$…$`, `$$…$$`, `\(…\)` and `\[…\]` using a
separate MiTeX renderer for chat. Other Markdown buffers keep their own
delimiter settings. MiTeX supports a subset of LaTeX. Code fences are useful
for literal examples.

Use Markdown image syntax with a relative or absolute path inside the session
directory. Use `![Figure](<figures/my plot.png>)` for spaces. The plugin
previews PNG, JPEG, WebP and GIF files supported by Snacks. It leaves URLs,
outside paths (including symlinks out of the project), and missing files as
text. Ask Codex to save figures under the project and embed them in its reply.
Only completed replies trigger figure previews.

### Options and permissions

To customize the local spec, use this instead of the one-line installation.

```lua
local specs = dofile(vim.fn.expand("~/Documents/neovim/lazy.lua"))
specs[1].opts = {
  layout = "float", -- "vsplit", "split", "float", or "buffer"
  cmd = { "codex", "app-server" },
  math = true,
  images = true,
  diagrams = true,
  -- model = "...",
  -- effort = "high", -- must be supported by the selected model
  -- sandbox = "read-only",
  -- approval_policy = "on-request",
}
return specs
```

General chat inherits the Codex configuration. Actions allowed by the
active policy may run without a prompt. Use `/permissions read` for read-only
turns, `/permissions ask` for the untrusted-command policy and
`/permissions default` to restore the thread's starting policy. Plan mode
uses the experimental collaboration API and requests a read-only sandbox.
`/default` leaves Plan mode without cancelling a separate permission choice.

Command and file-change prompts default to decline. Additional permissions
require an explicit one-turn decision. The native UI declines MCP elicitation
requests and does not handle device verification or secret inputs. Use the
official CLI for client-specific interactions. Native feature coverage depends
on the installed app-server protocol.

## Checks

After loading the plugin, run `:checkhealth codex_native`. For renderer
diagnostics use `:checkhealth math-conceal` and `:checkhealth snacks`.
If Codex cannot start, check `:echo exepath('codex')` inside Neovim.

Run the offline integration suite from the repository root with Python 3
and Neovim. The rendering test also needs the Markdown parsers and optional
Node dependencies. The rich rendering test needs the installed Lazy plugins.
No model account or graphics terminal is needed.

```sh
nvim --headless -u NONE -i NONE -l tests/run.lua
nvim --headless -u NONE -i NONE -l tests/completion.lua
nvim --headless -u NONE -i NONE -l tests/quotes.lua
nvim --headless -u NONE -i NONE -l tests/chats.lua
nvim --headless -u NONE -i NONE -l tests/passage.lua
nvim --headless -u NONE -i NONE -l tests/controls.lua
nvim --headless -u NONE -i NONE -l tests/native.lua
nvim --headless -u NONE -i NONE -l tests/render.lua
nvim --headless -u NONE -i NONE -l tests/rich.lua
```
