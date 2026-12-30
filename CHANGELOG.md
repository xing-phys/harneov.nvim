# Changelog

## Unreleased

- Open chat links with **gx** in your Mac browser from Neovim on Linux over SSH, including inside tmux. See the [browser bridge setup](doc/guide.md#open-links-on-your-mac).

## [0.4.0](https://github.com/xing-phys/harneov.nvim/releases/tag/v0.4.0) · 2026-12-30

### Harneov Home

- Browse recent and running conversations with `:HarneovHome`. Preview a chat with **p**, search with **/**, or start one with **n**.
- Open Neovim in `~/Harneov` to browse projects together. Subdirectories and symlinks resolve to their real project paths. Configure another root with `workspace`.
- Press **gH** to return home from a chat. Background conversations continue running while Neovim stays open.

### During a turn

- **Ctrl-T** steers the active task. Guidance appears in the footer until the server accepts it, then moves into the transcript.
- **Ctrl-S** queues a follow-up. Press **Q** to edit, remove, promote or resume queued prompts.
- Defer a structured Codex question and press **a** in the chat to answer later.

### Compatibility and upgrade notes

- The bundled `<leader>ac` mapping now opens Home in the current window. Use `:Harneov` for direct access or `:HarneovPick` for the compact picker. Existing **H** and **L** mappings remain available.
- Chat windows respect Neovim's line-number settings. User messages use the theme's Identifier highlight.
- On Neovim 0.13.0, chat windows use conceal level 1 to avoid a wrapped Markdown crash. Some hidden delimiters may occupy one space.

[Compare with v0.3.0](https://github.com/xing-phys/harneov.nvim/compare/v0.3.0...v0.4.0)

## [0.3.0](https://github.com/xing-phys/harneov.nvim/releases/tag/v0.3.0) · 2026-12-29

- Bundled a lazy.nvim preset with Markdown, math and image rendering.
- Added layout shortcuts, file completion and a keyboard reference.
