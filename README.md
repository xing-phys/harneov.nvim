# harneov.nvim

**A multi-project Codex workspace in Neovim.**

Start a task in one repository, switch to another, and come back to the
running conversation with your draft intact. Harneov Home brings open chats
and saved sessions together in a single buffer.

![Harneov Home showing five sample projects, a running task and a selected conversation](doc/home.png)

[Install](#installation) · [First chat](#quick-start) · [Workspaces](#home-and-workspaces) · [User guide](doc/guide.md) · [Release notes](CHANGELOG.md) · [MIT license](LICENSE)

- **Guide a running task.** Steer with **Ctrl-T** or queue the next prompt with **Ctrl-S**.
- **Ask about a selection.** Quote code or manuscript text in a chat, or branch off into a side conversation.
- **Review results in the editor.** Inspect patches, follow file links, and read equations and plots alongside your source.

Harneov is an independent frontend for the local
[Codex app server](https://developers.openai.com/codex/app-server/).
It shares your CLI sign-in, project settings and session history.
Tested with codex-cli 0.180.0 and Neovim 0.13.0 on Linux.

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
    version = "v0.4.0",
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
and run `:checkhealth harneov` to verify your setup.

Using Neovim over SSH from macOS? Set up the [browser bridge](doc/guide.md#open-links-on-your-mac)
on the development branch to open chat links with **gx** from inside tmux.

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
git clone --branch v0.4.0 https://github.com/xing-phys/harneov.nvim.git \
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

1. Open Neovim in a project. Press **Space a c** or run `:HarneovHome`.
2. Press **n** to start a chat or **j/k** and **Enter** to resume one.
3. Press **i**, type a prompt and send it with **Ctrl-S**. Try asking
   “Where are the tests for this project, and how do I run them?”
4. Press **gH** to return home while Codex works. Press **q** on Home
   to return to the previous buffer.

**Upgrading from v0.3.0?** The bundled **Space a c** now opens Home.
Use `:Harneov` for direct chat access or `:HarneovPick` for a compact picker.
**H** and **L** remain available for buffer navigation.

### Everyday shortcuts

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
The **❯_** entry opens Home. Switching layouts keeps the conversation and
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

For more shortcuts, see the [composer and agent controls](doc/guide.md#agent-controls),
[steering and queues](doc/guide.md#steering-and-queuing), and
[questions](doc/guide.md#answering-questions-during-a-turn).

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

## Configuration and commands

See the [user guide](doc/guide.md) for the [configuration example](doc/guide.md#options-and-permissions),
permissions, slash commands, CLI handoff, and manuscript revisions.
Run `:help harneov` for the in-editor reference.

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
