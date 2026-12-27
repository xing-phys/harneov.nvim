# codex-math.nvim

Select a passage, discuss it with Codex, and accept a proposed revision directly
in your manuscript. Start a conversation in the current directory and read its
replies in a searchable, listed Markdown chat buffer. Move the conversation
between a split, a float, and your editing window without starting over.

The plugin talks to [Codex app-server](https://developers.openai.com/codex/app-server/)
over stdio. [math-conceal.nvim](https://github.com/pxwg/math-conceal.nvim)
renders equations while text arrives. [Snacks Image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md)
places local figures in completed messages. Yank text normally to copy the source.

## Try the rendering demo

With the dependencies below already installed through lazy.nvim, run this from
the checkout in Ghostty or Kitty.

```sh
nvim -n -i NONE -u tests/demo.lua
```

The demo uses Python 3 to simulate a streamed answer. It never starts Codex.
Look for two inline equations, two display equations, and a fenced example
that stays literal. To preview a plot too, put a PNG named `oscillation.png`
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

Create `~/.config/nvim/lua/plugins/codex-math.lua` with the following line.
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

## Models, reasoning effort and saved sessions

Inside the chat, press a key in Normal mode or run the corresponding command
from your manuscript. Type to filter the Snacks picker and press **Enter** to
select. A dot marks the current choice.

| Key | Command | Action |
| --- | --- | --- |
| **m** | `:CodexModel` | Choose a model from the connected Codex server |
| **e** | `:CodexEffort` | Choose a reasoning effort supported by that model |
| **s** | `:CodexSessions` | Search and resume saved conversations for this directory |
| **n** | `:CodexNew` | Start a fresh thread using the configured defaults |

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
**i** to continue. Earlier manuscript revisions appear as historical text.
Select the passage again if you want to apply a new revision.

For the other direction, use `:echo b:codex_thread_id` in the chat to get
its full ID. After the turn finishes, use `codex resume <thread-id>` from
the same directory and Codex home. Finish in one client before switching
to the other. Open chats do not live-sync across clients.

Before switching or starting a session, finish or interrupt the current turn,
send or clear your draft, and press **x** to dismiss any pending revision
and detach its passage. If a history request fails, the previous conversation
stays open. Use `:CodexReset` to explicitly discard local state and restart
a disconnected server.

## Discuss or revise a manuscript

1. In a Markdown, Typst, LaTeX or other text buffer, use **v** for a phrase
   or **V** for whole lines. A selection can span paragraphs.
2. Press **Space a q** to discuss it, or **Space a r** to request a revision
   immediately. Replace Space with your leader if customized. The equivalent
   commands in Visual mode are `:CodexAsk` and `:CodexRevise`. Keep the
   automatic `'<,'>` range when typing the command.
3. The chat quotes the passage and labels it with the file name and
   original line numbers. Write your request and press **Ctrl-S** or
   **Esc** then **Enter**. The composer title shows whether you're asking
   or revising.
4. In the chat, press **i** for a follow-up question or **r** for a revision.
   The passage stays attached so you can discuss an interpretation before
   changing the wording.

For example, first ask “Do these data support diffusion, or only a transient
power law?” Then press **r** and ask “Qualify the claim in the final sentence.
Keep the measured exponent, equation labels and citations intact.”

| In the chat | Effect |
| --- | --- |
| **a** or `:CodexApply` | Replace the highlighted passage with the proposed wording and detach it |
| **x** or `:CodexDismiss` | Reject a pending proposal, keeping the passage for discussion. With no proposal, detach it |
| **r** or `:CodexRevise` | Request a new version. Sending a new revision request supersedes the previous proposal |

**Review before applying.** Only a successful structured response can become a
proposal. Check the meaning, math and source syntax yourself. Accepting makes
one undoable edit in the original buffer. Press **u** there to undo, or
`:write` to save. Changes elsewhere can move the selection. If the selected
text itself changes or its buffer closes, the plugin refuses to overwrite it.
Dismiss the proposal and reselect the text. Rectangular selections are unsupported.

The plugin reads the current buffer, including unsaved text, without yanking.
Submitting a passage prompt sends its text, file name, original line numbers,
filetype and your request. Follow-ups include the attached passage again.
These turns request a read-only sandbox and decline command and file-change
approval requests. Normal chat resumes the thread's original policy after
detaching. Detaching stops including the passage in new prompts. Previous
messages remain in the thread. Use `:CodexNew` for a fresh conversation.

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

### Math and figures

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
  -- model = "...",
  -- effort = "high", -- must be supported by the selected model
  -- sandbox = "read-only",
  -- approval_policy = "on-request",
}
return specs
```

For general chat, Codex chooses the model, sandbox and approval policy from its
configuration. Actions already allowed by that policy may run without a
prompt. When the server asks for command or file-change approval, the plugin
offers a one-time decision with **Decline** preselected. It declines requests
missing the action details and grants no additional permission profiles.
Unknown server requests return an explicit error. This is a text chat client
with a multiline composer, not an emulator for CLI slash commands or a full
tool log.

## Checks

After loading the plugin, run `:checkhealth codex_math`. For renderer
diagnostics use `:checkhealth math-conceal` and `:checkhealth snacks`.
If Codex cannot start, check `:echo exepath('codex')` inside Neovim.

Run the offline integration suite from the repository root with Python 3
and Neovim. It does not require a model account or graphics terminal.

```sh
nvim --headless -u NONE -i NONE -l tests/run.lua
nvim --headless -u NONE -i NONE -l tests/passage.lua
nvim --headless -u NONE -i NONE -l tests/controls.lua
```
