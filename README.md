# dotfiles

Single source of truth for shell, terminal, editor, and AI-tooling config
on macOS. Live locations are **symlinks back into this repo** — edit either
side, git sees the change.

## Layout

```
home/              → ~/                                  shell rcs, .gitconfig, .p10k.zsh
config/nvim/       → ~/.config/nvim                      neovim (kickstart-based, lazy-lock committed)
config/rex/init.lua → ~/.config/rex/init.lua             Rex server bindings
config/hunk/       → ~/.config/hunk                      diff review TUI
config/mddog/      → ~/.config/mddog                     Markdown reader (mdd): fonts, full-width images
config/mddog/bin/mdd-d2 → ~/.local/bin/mdd-d2           D2 diagram preview for mdd
config/zed/        → ~/.config/zed/*                     Zed: settings, keymap, tasks, debug configs, themes (macOS)
config/aerospace/  → ~/.config/aerospace                 tiling window manager
config/borders/    → ~/.config/borders                   window borders (JankyBorders)
config/pi/         → ~/.pi/agent/*                       pi coding agent (see below)
../agent-skills/   → ~/.agents/skills                    my skills, their own repo (install.sh clones it)
vscode-insiders/   → ~/Library/.../Code*/User            settings, keybindings, snippets (shared with stable VS Code)
config/themes/void-ink/ → ~/.vscode/extensions/dotfiles.void-ink-1.0.0  Void Ink VS Code theme (macOS)
Brewfile           full machine manifest for `brew bundle`
install.sh         idempotent bootstrap
githooks/          pre-commit: verifies generated AGENTS files match fragments
```

## Getting started (fresh machine)

```bash
xcode-select --install
git clone https://github.com/AnshulJ98/dotfiles.git ~/Dev/dotfiles
cd ~/Dev/dotfiles
./install.sh            # add --work to link the work AGENTS variant for pi
```

`install.sh` is idempotent — re-run anytime to relink anything that
drifted. It installs Homebrew and the Brewfile, creates all symlinks,
clones the zsh plugins `.zshrc` depends on (powerlevel10k,
fast-syntax-highlighting, zsh-autosuggestions), and bootstraps nvim
plugins and Mason tools headlessly. Replaced files are backed up to
`*.bak.<unix-ts>` next to the originals.

Manual steps afterwards:

| Step | Command |
|------|---------|
| GitHub auth | `gh auth login` |
| SSH key | `ssh-keygen -t ed25519 -C "joshianshul98@gmail.com"` |
| Rex (optional) | Follow the setup below. |
| VS Code on macOS (optional) | `code --install-extension asvetliakov.vscode-neovim --install-extension vspacecode.whichkey --install-extension esbenp.prettier-vscode` |

**Rex setup (optional):**

- On both servers (Mac and winpc), `install.sh` only links
  `config/rex/init.lua` to `~/.config/rex/init.lua` for Rex; it does not
  install the app or apply Mac preferences. On each running server, run
  `rex config reload` locally.
- Fresh Mac: install Rex and its CLI, Iosevka Term and Iosevka Nerd Font.
  Open Rex and enable Settings > General > Remote Control. From this repo,
  run `bash config/rex/setup.sh` to apply Mac preferences (including
  Developer Mode for New Quick Switcher), then `theme --import-rex` once.
  Use `theme NAME` thereafter.
- Manually set the global Quick Terminal shortcut to Ctrl+Opt+T and use
  File > Add Remote Host to add winpc via SSH. Optionally enable
  Developer > Experimental Features > Advanced appearance for
  blur/transparency.

**Zed (macOS):** In Vim normal mode, `Space ?` opens the commented bindings.
`Ctrl+Cmd+O` opens Remote Projects; pick `winpc` to work over SSH.
For Pi, use `pi attach 9229 (installed JS)` if a mapped source opens blank.

On the Mac, `config/nvim/check.sh` checks the normal-mode Space keys (global,
Markdown and gitsigns) against `config/zed/leader-check.lua` and checks the
generated themes. Review new keys by hand; Zed actions are not nvim plugins.
Regenerate the themes with `python3 config/zed/gen_zed_themes.py`.

**File-open defaults:** On a new Mac, inspect current file handlers, propose
differences, and ask before applying them. Keep Neovim where configured
(terminal and Git); use Zed as the macOS fallback for plain text, Markdown,
code, scripts, and config (e.g. JSON/YAML/TOML, Lua), explicitly including
`.ts` and `.tsx`. macOS can treat `.ts` as video: use Open With VLC for
actual `.ts` videos. Keep local HTML in the browser and CSV/TSV in Numbers.
Other formats and web links keep their apps; set no blanket default for
generic data.

## pi: generated AGENTS files

`config/pi/agents-md/` holds instruction fragments. `build-agents.sh`
concatenates them into `AGENTS.md` (home) and `AGENTS.work.md` (work).
Both are **generated; never edit them directly**. The
repo's pre-commit hook (`githooks/`, wired by install.sh via
`core.hooksPath`) runs `build-agents.sh --check` and fails the commit on
drift. To change agent instructions: edit a fragment, run
`config/pi/build-agents.sh`, commit both.

## Daily workflow

Edit a config in either location (they are the same file), then:

```bash
cd ~/Dev/dotfiles
git diff && git add -p && git commit && git push
```

## What is intentionally NOT here

- **Credentials** — gh and pi keep tokens in the macOS Keychain
  or local state dirs; nothing secret is committed. `codexbar` config
  stays machine-local for the same reason.
- **Machine-local skills** — `~/.pi/agent/skills-local/` is an extra pi
  skills dir outside the repo for per-machine skills.
- **Runtime state** — session stores, logs, caches, lock files
  (`.gitignore` covers the known offenders). `lazy-lock.json` is the
  exception: committed to pin nvim plugin versions.

## Notes

- Prompt is powerlevel10k (`home/.p10k.zsh`); plugins live in
  `~/.zsh/plugins`, cloned by install.sh, not brew.
- Symlinks over GNU Stow: same effect, one fewer dependency, and
  `ls -la ~/.config` shows exactly where each link points.
- The Brewfile is a full `brew bundle dump` of the machine, casks and
  npm/go/uv globals included. Regenerate with
  `brew bundle dump --file=Brewfile --force --no-vscode` after installing
  or removing tools. Review the dump before keeping it: kitty and zmx are
  retired and uninstalled; don't reintroduce them.

## License

MIT, see [LICENSE](LICENSE). Files taken from other projects keep their own
notice: `config/nvim/LICENSE.md`, and the headers of
`config/pi/extensions/background.ts`, `context-bar.ts`, `polish-chrome.ts` and
`config/pi/lib/pi-tidy-split-diff.ts`.
