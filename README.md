# harneov.nvim

**Bring your harness into Neovim.**

Harneov lets you work with an AI agent in a Neovim buffer. Select a passage
to ask a question, inspect a patch, or open a side chat to explore an idea
without losing your place. Read equations, plots and code alongside your files.

**Codex is the first supported harness.** Harneov is an independent frontend
for the local [Codex app server](https://developers.openai.com/codex/app-server/).
It shares your CLI sign-in, project settings and session history. Tested with
codex-cli 0.180.0 and Neovim 0.13 on Linux.

[Install](#installation) · [Shortcuts](#quick-start) · [Demo](#try-the-rendering-demo) · [Configuration](#options-and-permissions) · [MIT license](LICENSE)

## Installation

Use Neovim 0.11 or newer and install the [Codex CLI](https://developers.openai.com/codex/cli/)
on the machine running Neovim. Check `codex --version` and `codex login status`
in your terminal. Run `codex login` if needed.

### Recommended setup with lazy.nvim or LazyVim

Use a recent [lazy.nvim](https://github.com/folke/lazy.nvim) with its default
package support enabled. Add this entry to your plugin list. In LazyVim,
save the following as `~/.config/nvim/lua/plugins/harneov.lua`.

```lua
return {
  {
    "xing-phys/harneov.nvim",
    branch = "main",
    dependencies = {
      {
        "pxwg/math-conceal.nvim",
        version = "0.2.4",
        build = vim.fn.executable("typst-concealer-service") == 0
          and "cargo build --release --manifest-path service/Cargo.toml" or false,
      },
    },
    opts = { layout = "vsplit", math = true, images = true },
  },
}
```

The bundled [lazy.lua](lazy.lua) supplies the shortcuts and UI dependencies.
Keep the explicit math-conceal build setting above. It takes precedence over
lazy.nvim’s automatic LuaRocks detection and uses the bundled Rust service.
Prepare the tools below before installation, then restart Neovim and run
`:Lazy install` if needed. Install missing parsers with
`:TSInstall markdown markdown_inline latex`. Restart after installation
and open a project. Press **Space a c** or run `:HarneovHome`. Use **j/k**
and **Enter** to resume a conversation or **n** to start one. The chat opens
in the current window. Press **gH** to return home. In a chat, press **i**
to compose and **Ctrl-S** to send. Run `:checkhealth harneov` after loading
the plugin to verify your setup.

### Recommended rendering plugins

| Plugin | What it does | Setup |
| --- | --- | --- |
| [render-markdown.nvim](https://github.com/MeanderingProgrammer/render-markdown.nvim) | Headings, lists, quotes, code blocks and tables | Install the Markdown and Markdown inline parsers. The preset leaves equations to math-conceal. |
| [math-conceal.nvim](https://github.com/pxwg/math-conceal.nvim) | Inline and displayed equations | The preset pins 0.2.4. Install Rust and Cargo for the automatic service build, or provide a matching `typst-concealer-service` on PATH. Install the LaTeX parser. |
| [Snacks Image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md) | Local plots and rendered diagrams | Install ImageMagick and use a terminal with Kitty graphics support, such as Ghostty or Kitty. Snacks math rendering is disabled. |

For the full setup, install the build tools required by
[nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter).
MiTeX may download its Typst package on first use. If the equation service
build failed, install Cargo, ensure Neovim can find it and run
`:Lazy build math-conceal.nvim`. The renderer settings are in [lazy.lua](lazy.lua).
If you already use these plugins, keep one setup per plugin and merge your
preferences through lazy.nvim options.

Install **ripgrep** for project file search and **which-key.nvim** for
shortcut hints. For optional Mermaid previews, install Node.js and npm and
add `build = "npm ci --ignore-scripts"` alongside `version` in the Harneov
spec. Run `:Lazy build harneov.nvim` if the plugin is already installed.

### Minimal setup without lazy.nvim

Clone the release into Neovim's native package directory. This example uses
the default data path on Linux.

```sh
git clone https://github.com/xing-phys/harneov.nvim.git \
  ~/.local/share/nvim/site/pack/plugins/start/harneov.nvim
```

For a text-only setup, put this in your `init.lua`. Global leader shortcuts
come from the Lazy preset, so define the ones you want yourself.

```lua
vim.cmd.packadd("harneov.nvim")
require("harneov").setup({ math = false, images = false })
vim.keymap.set("n", "<leader>ac", "<cmd>HarneovHome<CR>", { desc = "Harneov home" })
vim.keymap.set("x", "<leader>aq", ":HarneovAsk<CR>", { desc = "Ask about selection" })
```

A chat runs in its project's directory.
It does not automatically send your current file or selection. The agent
can access files according to its permissions. Review them with
`:HarneovPermissions` before starting work.

## Quick start

The tables use **Space** for `<leader>`. Substitute your own leader if it
differs. Open `:help harneov` for an in-editor reference.

| Action | LazyVim keys | Command |
| --- | --- | --- |
| Browse projects and conversations | `Space a c` or `gH` in chat | `:HarneovHome` |
| Use the compact session picker | | `:HarneovPick` |
| Show or hide the current chat | `Space a t` | `q` in chat hides it |
| Switch between a float and the last split | `Space a f` | `:Harneov float` opens a float |
| Move chat to the right or below | `Space a v` / `Space a h` | `:Harneov vsplit` / `:Harneov split` |
| Use the current window | `Space a b` | `:Harneov buffer` |
| Compose a prompt | `Space a q` | `:HarneovAsk` |
| Resume a saved chat | `Space a s` | `:HarneovSessions` |
| Inspect the latest patch | `Space a d` | `:HarneovDiff` |
| Choose permissions | `Space a p` | `:HarneovPermissions` |
| Start another chat | `Space a n` or `n` in chat | `:HarneovNew` |
| Start a chat in a second pane | | `:HarneovNew vsplit` |
| Search native actions | `Space a m` or `?` in chat | `:HarneovMenu` |
| Ask with selected text from a file or chat | Visual `Space a q` | `:HarneovAsk` |
| Quote an earlier reply in chat | Visual `Enter` | `:HarneovAsk` |
| Quote in a new side chat | Visual `Space a s` or `gS` in chat | `:HarneovSide` |
| Quote in an existing side chat | Visual `Space a S` or `S` in chat | `:HarneovSides` |
| Browse this conversation's side chats | `S` in chat | `:HarneovSides` |
| Return to the parent chat | `gP` in chat | `:HarneovParent` |
| Annotate or remove a quote | `Ctrl-G` in the composer | `:HarneovContext` |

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

## Home and workspaces

Start Neovim in a project and press **Space a c** to see that project's
open and saved conversations. The home buffer lists history without starting
a thread. Press **q** to return to your file.

For a multi-project view, put projects or directory symlinks under
`~/Harneov`. Each project can have its own Git repository. For example,
if your repository already lives at `~/Documents/paper`, run

```sh
mkdir -p ~/Harneov
ln -s ~/Documents/paper ~/Harneov/paper
cd ~/Harneov
nvim +HarneovHome
```

**All projects** combines the workspace root and its immediate, non-hidden
subdirectories. Harneov resolves links to their real paths before listing
history or launching Codex. Duplicate and broken links are skipped. Select
**Workspace** to work in the parent directory itself. Codex permissions
still apply to linked directories.

Set `opts.workspace = "~/Research"` to choose another root, or set it to
`false` to disable automatic workspace mode. Use `:HarneovHome ~/Research`
for a one-off workspace without changing Neovim's directory.

| Home key | Action |
| --- | --- |
| **Tab** | Switch between projects and chats, including in narrow windows |
| **j / k**, **Enter** | Move and open a project or chat. Clicking a row also opens it |
| **n** | Start a chat in the selected project. From All projects, choose a directory first |
| **/** | Search conversation titles across the projects on this page |
| **a** | Toggle between open chats and all chats |
| **p** | Preview a saved summary or an open chat's transcript. Enter opens the chat |
| **t** | Open the selected project in a new tab with its own working directory |
| **W** | From a single-project home, open the configured workspace |
| **R** | Discover added projects and reload saved history |
| **?**, **q** | Show shortcuts or go back |

Open chats in this Neovim process update live. Working chats appear first,
followed by open buffers and recently updated history. Use **R** after
changes in another client. Side chats remain accessible from their parent.
When editing a project file from the workspace root, file actions such as
Visual **Space a q** use the file's project. Browsing the homepage leaves
the editor's working directory unchanged.

## Try the rendering demo

With the recommended plugins installed through lazy.nvim, run this from
the checkout in Ghostty or Kitty.

```sh
nvim -n -i NONE -u tests/demo.lua
```

The demo uses Python 3 to simulate a streamed answer. It never starts Codex.
Look for four equations, a Markdown table, a local link and a footnote.
Mermaid previews also require the optional npm dependencies. Send `show tools` to explore simulated activity and a patch. To preview a plot too, put a PNG named `oscillation.png`
in the checkout. That fixture is optional and is not distributed. Exit with
`:qa` and use a normal Neovim session for real conversations.

## SSH

Run both Neovim and Codex on the remote host. Snacks can transmit image
data over SSH. **For equations**, the stock math-conceal 0.2.4 terminal
transport sends a file path that a remote terminal cannot read. Graphical equations over SSH require a direct-transfer transport (`t=d`),
which is not bundled. Use `math = false` to disable graphical equations. If terminal detection times out
over SSH in Ghostty, try `SNACKS_GHOSTTY=1 nvim`.

## Files, tools and slash commands

Submit a slash command in the composer or use `:HarneovAsk /command`.
Submit `/` or `/help` to browse the menu. Unknown commands stay local.
Use `//` for a literal leading slash.

### Ask about selected text

1. Use **v** for a phrase or **V** for whole lines in a file or a Codex
   conversation. You can select across paragraphs or drag with the mouse
   when Neovim mouse support is enabled.
2. Press **Space a q** (or **Enter** in a chat selection). The composer
   opens with a quote preview above your draft. You can also type
   `:HarneovAsk` in Visual mode, keeping the automatic `'<,'>` range.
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
latest quote and a count of other attachments. Use `:HarneovAdd` with a range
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
| `/attach [path]` | `:HarneovAttach` | Project file or image |
| `/buffer` | `:HarneovBuffer` | Source buffer used to open the chat |
| `/buffers` | `:HarneovBuffers` | Chosen open buffer |
| `/diagnostics` | `:HarneovDiagnostics` | Source diagnostics with positions |
| `/quickfix` | `:HarneovQuickfix` | Quickfix entries |
| `/skills` | `:HarneovSkills` | A skill discovered by Codex |
| `/context` | `:HarneovContext` | Annotate quotes or remove attachments |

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
| | `/plan [request]` | `:HarneovPlan` | Enter read-only Plan mode |
| | `/default [request]` | `:HarneovDefault` | Leave Plan mode |
| `p` | `/steps` | `:HarneovSteps` | Watch the reported checklist |
| | `/steer guidance` | `:HarneovSteer` | Guide a running general turn |
| `Q` | `/queue [prompt]` | `:HarneovQueue` | Manage the queue or submit a follow-up |
| `a` | `/answer` | `:HarneovAnswer` | Answer pending Codex questions |
| `Ctrl-C` | `/stop` | `:HarneovStop` | Interrupt |
| `t` | `/tools` | `:HarneovTools` | Inspect activity and output |
| | `/agents` | `:HarneovAgents` | Monitor child agents |
| `d` | `/diff` | `:HarneovDiff` | Inspect the current or latest patch |
| | `/changes` | `:HarneovChanges` | Open changed files in quickfix |
| | `/compare [path]` | `:HarneovCompare` | Compare a file with Git HEAD in a diff tab |
| | `/review [instructions]` | `:HarneovReview` | Review uncommitted changes or a custom target |
| | `/mcp` | `:HarneovMCP` | List servers, authentication and tools |
| | `/permissions` | `:HarneovPermissions` | Choose a policy for later prompts |

Press **Enter** on an activity row to inspect it. **Backspace** returns
to the list and **q** closes the panel. Details keep the most recent 64 KiB
of tool output. Only public reasoning summaries are shown. In Agents press
**Enter** for details and **r** for available child messages. In Diff press
**Enter** below a patch header to open the file. Compare includes all edits
relative to HEAD, including your own unsaved work. Clean buffers with
`autoread` follow reported patches. Modified buffers are never forcibly
reloaded.

### Steering and queuing

During a general chat turn, press **Ctrl-S** or Normal-mode **Enter** in the
composer to queue a follow-up. Press **Ctrl-T** to guide the active turn
instead. **Ctrl-Enter** also steers if your terminal distinguishes it from
Enter. When idle with an empty queue, either shortcut sends immediately.
Slash commands still run as commands.

While a steer is sending, its text appears at the bottom of the chat.
When the Codex server accepts it, the message moves into the transcript
at that point in the reply. Further output appears below it.

Each chat sends its queued prompts in order after successful turns. The
footer previews the first three. Press **Q** in chat or use `/queue` to see
the full list. Move with **j/k**, press **d** to remove a prompt, **s** to
steer with it now, or **e** to edit. Save with **Ctrl-S** or cancel with
**Esc**. Editing pauses the queue. Press **r** in the list to resume.

Stopping, a failed turn, or a turn ending with unanswered questions also
pauses the queue. Answer pending questions before resuming. Each prompt
keeps its own attachments and quotes. Hiding a chat keeps its queue running.
Deleting its buffer or exiting Neovim discards unsent prompts.

### Answering questions during a turn

When Codex sends a structured asynchronous question, a floating picker opens
if you're in Normal mode in that chat. If you're editing elsewhere, Harneov
shows a notification and marks the chat's window bar. Codex can keep working.

Use **j/k** and **Enter** to choose, or select **Other…** to type an answer.
Questions without choices open a text box directly. Press **Esc** to defer
and **a** in the chat to return. For a group of questions, Harneov keeps
confirmed answers locally until you confirm the last one.

Answers guide the active turn. If it finishes first, the picker shows
**Follow-up** and submitting starts a new turn in the same chat. Queued
attachments and drafts stay separate. Interrupting the turn, starting a
different prompt or closing the chat buffer clears pending questions.
Ordinary questions written as prose stay in the transcript.

## Conversations as buffers

Each conversation has its own listed buffer, named after the chat. A unique
`harneov://` prefix keeps duplicate titles distinct. Use `:ls`, `:buffer` or
your usual buffer picker. Rename the chat with `:HarneovRename` to update its
buffer name too. Side chat names start with **↳**.

Press **n** to start another chat in the same pane. The previous chat keeps
its draft, quotes, model settings, activity and any running turn. Use
`:HarneovNew vsplit`, `:HarneovNew split` or `:HarneovNew float` to see two chats
at once. From a file, `:Harneov` and Visual **Space a q** target the chat you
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
| **m** | `:HarneovModel` | Choose a model from the connected Codex server |
| **e** | `:HarneovEffort` | Choose a reasoning effort supported by that model |
| **s** | `:HarneovSessions` | Focus an open chat or resume a saved chat for this directory |
| **n** | `:HarneovNew` | Start a fresh thread using the configured defaults |

Use `/model`, `/effort`, `/sessions` and `/new` for the same pickers
and actions from the composer.

| Chat key | Composer | Ex command | Effect |
| --- | --- | --- | --- |
| `f` | `/fork` | `:HarneovFork` | Branch from the latest completed turn |
| `gF` | `/fork here` | `:HarneovFork here` | Branch through the reply under the cursor |
| | `/fork pick` | `:HarneovFork pick` | Branch through a chosen completed turn |
| `b` | `/branches` | `:HarneovBranches` | Browse the conversation tree |
| `gS` | `/side [question]` | `:HarneovSide` | Start a side chat from the latest completed turn |
| `S` | `/sides` | `:HarneovSides` | Browse this chat's side chats |
| `gP` | `/parent` | `:HarneovParent` | Focus or reopen the parent |
| | `/rename My title` | `:HarneovRename` | Rename the current thread |
| | `/status` | `:HarneovStatus` | Inspect ID, policy and token counts |
| | `/limits` | `:HarneovLimits` | Inspect account limits and resets |
| | `/compact` | `:HarneovCompact` | Ask Codex to compact the context |
| | `/cli` | `:HarneovCLI` | Hand off to the official terminal UI |

The top bar shows the model, effort and last six characters of the thread ID.
Once Codex reports context usage, the bar estimates the percentage left from
the latest token count and the model's reported context window. This measures
conversation space, not account quota. The estimate disappears on a model or
thread change until Codex provides a new reading.

Changes to model and effort apply from the next prompt in this conversation.
Switching models preserves your effort if supported, otherwise the plugin
uses the new model's default. These controls never edit `~/.codex/config.toml`.

### Continue a conversation across Neovim and the CLI

Open Neovim in the same working directory and run `:HarneovSessions`. The
picker shows open conversations first, then saved interactive sessions from
the current Codex account on this host. Search by title, date, source or short ID. Select
a session to restore its messages, math and local image previews, then press
**i** to continue. You can quote a restored answer with Visual **Enter**.
Quotes and notes in the transcript stay with their original messages.

Only one app can write to a conversation at a time. Switching chats in the
desktop app may leave the previous chat open. If Neovim reports that the
chat is open elsewhere, close it there or quit the desktop app, then press
**s** in Neovim and select the chat again.

Use `:HarneovCLI` to release the native subscription and run `codex resume`
in a terminal tab. Exit the CLI normally to reload the native transcript.
From an empty conversation the command starts the CLI independently.
Use **s** afterwards to pick the saved session. Handoff requires the
standard local command, normal mode and default policy. The CLI handles
its own trust and authentication prompts.

For a separate terminal, use `:echo b:harneov_thread_id` in the chat to get
its full ID. After the turn finishes, use `codex resume <thread-id>` from
the same directory and Codex home. Finish in one client before switching
to the other. Open chats do not live-sync across clients.

Before CLI handoff, finish or interrupt the current turn, then send or clear
your draft and attachments. If a history request fails, the previous
conversation stays open. Use `:HarneovReset` to discard the current chat's
local state and start a new thread.

### Manuscript revisions

For a reviewable replacement in an unsaved buffer, run `:HarneovRevise`
on a file selection.
Only this command requests a structured, read-only proposal. Review the
wording, then use `:HarneovApply` for one undoable buffer edit or
`:HarneovDismiss` to discard it. Run `:HarneovDismiss` again to release the
highlight before CLI handoff. Applying fails if the original text
changed or its buffer closed. Ordinary chat never resends the highlighted
passage automatically.

## General chat

| Command | Action |
| --- | --- |
| `:Harneov` | Open or focus the session, initially in a vertical split |
| `:Harneov split` or `:Harneov vsplit` | Move it below or to the right |
| `:Harneov float` | Move it into a centered floating window |
| `:Harneov buffer` | Show it like a file in the current window |
| `:HarneovAsk` | Open the multiline composer |
| `:HarneovAsk Explain the dispersion relation` | Send a single prompt |
| `:HarneovStop` | Interrupt the active turn |
| `:HarneovReset` | Discard the local transcript and draft and start a fresh thread |

Press **i** or **Enter** in the transcript to compose. In Insert mode,
**Enter** inserts a newline. Send with **Ctrl-S** or **Esc** then **Enter**.
Use **Esc** then **q** to put the draft aside. Reopen the composer to continue.

In the transcript, **Ctrl-C** interrupts generation and **q** hides the chat.
Scroll up to read history and press **G** to follow the latest reply.
Use `:ls` and `:buffer` or a buffer picker to find the listed `harneov://` buffer.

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

The following options can be passed to `require("harneov").setup()` or used
as the `opts` table in your Lazy spec.

```lua
require("harneov").setup({
  layout = "float", -- "vsplit", "split", "float", or "buffer"
  cmd = { "codex", "app-server" },
  math = true,
  images = true,
  diagrams = true,
  -- model = "...",
  -- effort = "high", -- must be supported by the selected model
  -- sandbox = "read-only",
  -- approval_policy = "on-request",
})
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

After loading the plugin, run `:checkhealth harneov`. For renderer
diagnostics use `:checkhealth render-markdown`, `:checkhealth math-conceal`
and `:checkhealth snacks`.
If Codex cannot start, check `:echo exepath('codex')` inside Neovim.

On Neovim 0.13.0, Harneov uses `conceallevel=1` in chat windows to avoid
[a crash when wrapped Markdown is measured beside virtual lines](https://github.com/neovim/neovim/issues/43228).
Wrapping and math rendering stay enabled. Hidden Markdown delimiters may
occupy one space. The workaround leaves ordinary editing windows alone.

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
nvim --headless -u NONE -i NONE -l tests/pick.lua
nvim --headless -u NONE -i NONE -l tests/home.lua
nvim --headless -u NONE -i NONE -l tests/questions.lua
nvim --headless -u NONE -i NONE -l tests/queue.lua
nvim --headless -u NONE -i NONE -l tests/native.lua
nvim --headless -u NONE -i NONE -l tests/render.lua
nvim --headless -u NONE -i NONE -l tests/rich.lua
nvim --headless -u NONE -i NONE -l tests/stream_layout.lua
```
