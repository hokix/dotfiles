# dotfiles

<div align="center">

Cross-platform personal configuration for **macOS**, **Linux**, and **Windows**, managed with [GNU Stow](https://www.gnu.org/software/stow/).

<!-- Status -->
<a href="https://github.com/hokix/dotfiles/actions/workflows/lint.yml">
  <img alt="Lint" src="https://img.shields.io/github/actions/workflow/status/hokix/dotfiles/lint.yml?branch=master&label=Lint&logo=githubactions&logoColor=white&labelColor=302D41" />
</a>
<a href="https://github.com/hokix/dotfiles/actions/workflows/stow-test.yml">
  <img alt="Stow Test" src="https://img.shields.io/github/actions/workflow/status/hokix/dotfiles/stow-test.yml?branch=master&label=Stow%20Test&logo=gnu&logoColor=white&labelColor=302D41" />
</a>
<a href="https://github.com/hokix/dotfiles">
  <img alt="Last Commit" src="https://img.shields.io/github/last-commit/hokix/dotfiles?logo=git&color=8bd5ca&labelColor=302D41" />
</a>
<a href="https://github.com/hokix/dotfiles">
  <img alt="Repo Size" src="https://img.shields.io/github/repo-size/hokix/dotfiles?logo=codesandbox&color=DDB6F2&label=Size&labelColor=302D41" />
</a>

<br />

<!-- Platforms & Core Stack -->
<img alt="macOS" src="https://img.shields.io/badge/macOS-000000?logo=apple&logoColor=white" />
<img alt="Linux" src="https://img.shields.io/badge/Linux-FCC624?logo=linux&logoColor=000000" />
<img alt="Windows" src="https://img.shields.io/badge/Windows-0078D6?logo=windows&logoColor=white" />
<img alt="GNU Stow" src="https://img.shields.io/badge/GNU%20Stow-5EBD3E?logo=gnu&logoColor=white" />
<img alt="Zsh" src="https://img.shields.io/badge/Zsh-89dceb?logo=gnubash&logoColor=3b4252" />
<img alt="Neovim" src="https://img.shields.io/badge/Neovim%20(LazyVim)-57A143?logo=neovim&logoColor=white" />
<img alt="tmux" src="https://img.shields.io/badge/tmux-1BB91F?logo=tmux&logoColor=white" />

</div>

## Quick Start

### Prerequisites

- **GNU Stow**
- **Bash 4+** (required by [`stow-with-dirs.sh`](./stow-with-dirs.sh) for `mapfile`; macOS ships Bash 3.2 by default)

```bash
# macOS
brew install bash stow

# Debian / Ubuntu
sudo apt install bash stow
```

### Install & Deploy

Clone the repository into `~/dotfiles` (or set `DOTFILES_DIR` for another path) and deploy only the packages you want:

```bash
git clone https://github.com/hokix/dotfiles ~/dotfiles
cd ~/dotfiles

# List available packages
./stow-with-dirs.sh

# Dry-run preview without modifying $HOME
DRY_RUN=true ./stow-with-dirs.sh git nvim zsh

# Deploy selected packages
./stow-with-dirs.sh git nvim zsh tmux ai
```

To test a package against an isolated directory without touching `$HOME`:

```bash
tmp_home="$(mktemp -d)"
DOTFILES_DIR="$PWD" TARGET_DIR="$tmp_home" ./stow-with-dirs.sh ai
```

## Packages

Each top-level directory is an independent Stow package mirroring `$HOME`:

| Category | Packages | Highlights |
| --- | --- | --- |
| **Shell & Multiplexers** | [`zsh`](./zsh), [`bash`](./bash), [`tmux`](./tmux), [`zellij`](./zellij) | Zsh + Powerlevel10k; tmux (`C-x` prefix, TPM, Catppuccin Powerkit, resurrect/continuum, `fzf-pane-switch`, `ccmux` popup) |
| **Terminals** | [`ghostty`](./ghostty), [`wezterm`](./wezterm), [`kitty`](./kitty), [`alacritty`](./alacritty) | GPU-accelerated terminal configs across macOS, Linux, and Windows |
| **Editors** | [`nvim`](./nvim), [`vim`](./vim) | LazyVim-based Neovim setup (Go, C++, Java, DAP, Overseer, Oil, Snacks, AI, Blink) + classic Vim fallback |
| **AI Tooling** | [`ai`](./ai) | Unified config for Claude Code, Codex, GitHub Copilot, OpenCode, DeepSeek, MCPHub, MCPM, OpenSpec, Ponytail, and `ccmux` |
| **CLI & Dev Tools** | [`git`](./git), [`herdr`](./herdr), [`bat`](./bat), [`ripgrep`](./ripgrep), [`cloc`](./cloc), [`ctags`](./ctags), [`gdb`](./gdb), [`taplo`](./taplo) | Git defaults & commit template, Herdr config + plugin manifest sync, `ripgrep`/`.ignore`, `taplo` formatting |
| **Languages** | [`go`](./go), [`clang`](./clang), [`cpp`](./cpp), [`python`](./python) | `.golangci.yml`, `.clang-format`, VS Code C++/Go snippets, Conda & pip configs |

## How It Works

### File-Level Symlinks & Post-Links (`stow-with-dirs.sh` + `.stow-file-links`)

Use [`./stow-with-dirs.sh`](./stow-with-dirs.sh) as the unified entry point for all packages. Its behavior is controlled by [`.stow-file-links`](./.stow-file-links):

- **Listed packages** (currently `ai`, `git`, `herdr`):
  1. **Pre-creates nested target directories** (and unfolds existing directory symlinks pointing into the repo) so Stow creates file-level symlinks instead of folding whole directories—keeping runtime state, caches, and credentials out of Git.
  2. **Applies `.stow-post-links` rules** (`<link-path>:<target-path>`, relative to `$TARGET_DIR`) to wire cross-tool symlinks cleanly and safely (refusing to overwrite existing non-symlink paths).
- **All other packages** (e.g., `nvim`, `zsh`, `tmux`): deployed directly with standard `stow`, preserving default directory folding.

Run `./stow-with-dirs.sh` with no arguments to see each package's active mode, and check the script logs during deployment to confirm whether a package runs in `file-links` or `standard stow` mode.

### Shared AI Tooling (`ai`)

The [`ai`](./ai) package centralizes shared MCP server definitions, agents, and skills, then fans them out via [`ai/.stow-post-links`](./ai/.stow-post-links):

- `~/.config/mcphub/servers.json` → `~/.claude/.mcp.json`, `~/.copilot/mcp-config.json`, `~/.deepseek/mcp.json`
- `~/.config/agents` → `~/.claude/agents`, `~/.copilot/agents`
- `~/.agents/skills` → `~/.claude/skills`, `~/.deepseek/skills`

> [!NOTE]
> Always deploy `ai` with `./stow-with-dirs.sh ai` so post-links are created. Some prompts, agent definitions, and AI tool configs are adapted from upstream GitHub repositories.

### Local, Work & OS Overrides

Some packages expect minor machine-specific overrides kept outside the repository:

- **Git** ([`git/.gitconfig`](./git/.gitconfig)): automatically includes `~/.gitconfig-local`, `~/.gitconfig-url`, and `~/.gitconfig-job` (for repos under `~/workspace*/`) so private tokens and work identities stay untracked.
- **tmux** ([`tmux/.tmux.conf`](./tmux/.tmux.conf)): automatically sources `~/.tmux-osx` on macOS and `~/.tmux-linux` on Linux.
- **Herdr** ([`herdr/plugins.sh`](./herdr/plugins.sh)): export or install GitHub plugins declaratively via `./herdr/plugins.sh export` and `./herdr/plugins.sh install`.

> [!TIP]
> If you use the [`tmux-window-name`](https://github.com/ofirgall/tmux-window-name) plugin in tmux, install `libtmux` manually:
> ```bash
> python3 -m pip install --user --break-system-packages libtmux
> ```

## Testing & CI

Run the wrapper regression tests locally (uses a temporary directory and requires GNU Stow):

```bash
bash tests/stow-with-dirs-post-links.sh
```

GitHub Actions continuously checks:
- **Lint** ([`lint.yml`](./.github/workflows/lint.yml)): Neovim Lua (`luacheck`), shell scripts (`shellcheck`), YAML/JSON/TOML validation, and broken symlinks.
- **Stow Test** ([`stow-test.yml`](./.github/workflows/stow-test.yml)): dry-run checks for all packages plus real deployment tests on Ubuntu and macOS.

## Repository Stats

<!-- STATS_START -->
- **Configuration Packages:** 23
- **Neovim Lua Files:** 41
- **Shell Config Files:** 3
<!-- STATS_END -->
