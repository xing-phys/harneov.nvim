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
| Open the chat in the current directory | `Space a c` | `:Codex` |
| Search native actions | `Space a m` or `?` in chat | `:CodexMenu` |
| Ask with selected text from a file or chat | Visual `Space a q` | `:CodexAsk` |
| Quote an earlier reply in chat | Visual `Enter` | `:CodexAsk` |
| Annotate or remove a quote | `Ctrl-G` in the composer | `:CodexContext` |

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

## Models, reasoning effort and saved sessions

Inside the chat, press a key in Normal mode or run the corresponding command
from your editor. Type to filter the Snacks picker and press **Enter** to
select. A dot marks the current choice.

| Key | Command | Action |
| --- | --- | --- |
| **m** | `:CodexModel` | Choose a model from the connected Codex server |
| **e** | `:CodexEffort` | Choose a reasoning effort supported by that model |
| **s** | `:CodexSessions` | Search and resume saved conversations for this directory |
| **n** | `:CodexNew` | Start a fresh thread using the configured defaults |

Use `/model`, `/effort`, `/sessions` and `/new` for the same pickers
and actions from the composer.

| Chat key | Composer | Ex command | Effect |
| --- | --- | --- | --- |
| `f` | `/fork` | `:CodexFork` | Branch from the current tip |
| | `/fork pick` | `:CodexFork pick` | Branch through a chosen completed turn |
| `b` | `/branches` | `:CodexBranches` | Browse the conversation tree |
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
picker shows non-archived interactive sessions from the current Codex account
on this host, newest first. Search by title, date, source or short ID. Select
a session to restore its messages, math and local image previews, then press
**i** to continue. You can quote a restored answer with Visual **Enter**.
Quotes and notes in the transcript stay with their original messages.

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

Before switching or starting a session, finish or interrupt the current turn,
then send or clear your draft and attachments. If a history request fails,
the previous conversation stays open. Use `:CodexReset` to explicitly
discard local state and restart a disconnected server.

### Existing manuscript commands

The former Visual **Space a a** and **Space a r** shortcuts and chat
**r**, **a**, **x** mappings have been retired. For a reviewable replacement
in an unsaved buffer, explicitly run `:CodexRevise` on a file selection.
Only this command requests a structured, read-only proposal. Review the
wording, then use `:CodexApply` for one undoable buffer edit or
`:CodexDismiss` to discard it. Run `:CodexDismiss` again to release the
highlight before switching sessions. Applying fails if the original text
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

Each directory has one active thread in this Neovim process. Hiding the window
leaves the session running. Unloading/deleting its buffer or exiting Neovim
stops its server. There is no automatic resume after restart. Resetting
the local view does not delete history stored by Codex.

### Rich replies

**gf** follows a project file link, `file.jl:42:3` location or footnote.
**gx** opens a web link. Double-click a link or activity row to inspect it.
Press **yc** inside a code fence to copy its contents to the unnamed register.
Markdown tables use virtual padding. Mermaid fences can render inline
diagrams. Unsupported diagrams leave the source intact.

[math-conceal.nvim](https://github.com/pxwg/math-conceal.nvim) renders
equations while text arrives. [Snacks Image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md)
places figures in completed messages.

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
Node dependencies. No model account or graphics terminal is needed.

```sh
nvim --headless -u NONE -i NONE -l tests/run.lua
nvim --headless -u NONE -i NONE -l tests/quotes.lua
nvim --headless -u NONE -i NONE -l tests/passage.lua
nvim --headless -u NONE -i NONE -l tests/controls.lua
nvim --headless -u NONE -i NONE -l tests/native.lua
nvim --headless -u NONE -i NONE -l tests/render.lua
```
