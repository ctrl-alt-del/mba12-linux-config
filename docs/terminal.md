# Terminal setup: bash, readline, prompt, fzf, tmux

The interactive shell is configured from `dotfiles/`, which step 60 symlinks
into `$HOME`. Everything works with a stock Mint/Ubuntu install; optional
tools (fzf, ripgrep, git's prompt helper) are detected at runtime.

Tested on Linux Mint 22.3 (Ubuntu noble base): bash 5.2, xfce4-terminal
1.1.3, tmux 3.4, fzf 0.75. The fzf integration also supports the older 0.44
package that Ubuntu ships.

## What you get

| Area | Behaviour |
| --- | --- |
| History search | Up/Down search by prefix; an empty prompt keeps plain history behaviour |
| History | 200k entries, de-duplicated, timestamps, flushed after every command |
| Prompt | two lines, git branch/state, last exit status, terminal title |
| Completion | case-insensitive, coloured, hidden files, bracketed paste |
| fzf | Ctrl-R history, Ctrl-T files, Alt-C directories |
| fd / bat / zoxide | fast file search, syntax-highlighted cat, smart directory jumping |
| Pager | coloured `less` and man pages, no `~/.lesshst` |
| tmux | true colour, mouse, 50k scrollback, C-a prefix, current-dir splits |
| Terminal | 100 000 lines of scrollback in xfce4-terminal |

## Files

| File | Purpose |
| --- | --- |
| `dotfiles/.inputrc` | readline: key bindings, completion, colours, paste |
| `dotfiles/.bashrc` | history, shopt flags, PATH/MANPATH, pager, prompt, fzf |
| `dotfiles/.bash_aliases` | aliases grouped by topic; device helpers last |
| `dotfiles/.tmux.conf` | tmux defaults, colours, splits, status bar |

Step 60 moves any existing files to `~/.dotfiles-backup-<timestamp>/` before
linking, so nothing is silently overwritten.

## Apply

With the installer:

```bash
sudo ./install.sh --apply --only dotfiles
```

fzf comes from step 10 (`sudo ./install.sh --apply --only packages`), or
install it directly:

```bash
sudo apt install fzf
```

For a newer fzf, put the binary in `~/.local/bin` (the first `PATH` entry),
the man page in `~/.local/share/man/man1/` and the bash completion in
`~/.local/share/bash-completion/completions/fzf`; `.bashrc` puts those
directories on `PATH`/`MANPATH` and bash-completion loads the completion by
name. It tries `fzf --bash` first and falls back to `key-bindings.bash`.

Manually, on a similar machine (back up the originals first):

```bash
install -m 600 dotfiles/.inputrc      ~/.inputrc
install -m 600 dotfiles/.bashrc       ~/.bashrc
install -m 600 dotfiles/.bash_aliases ~/.bash_aliases
install -m 600 dotfiles/.tmux.conf    ~/.tmux.conf
```

Then open a new terminal tab. The scrollback is a terminal-emulator setting,
not a dotfile:

```bash
# xfce4-terminal: raise scrollback from the default 1000 to 100000 lines
xfconf-query -c xfce4-terminal -p /scrolling-lines -n -t uint -s 100000

# if the property already exists, drop -n and -t:
xfconf-query -c xfce4-terminal -p /scrolling-lines -s 100000
```

New tabs/windows pick it up; already-open tabs keep the old value. On other
emulators set the equivalent profile option (GNOME Terminal: "Limit
scrollback to").

## How it works

### Up/Down history search

Readline maps Up/Down to `history-search-backward` and
`history-search-forward` instead of plain previous/next history. Typing the
start of a command and pressing Up cycles only the matching entries; on an
empty line it behaves like normal history navigation.

Both encodings are bound: `\e[A`/`\e[B` (normal cursor keys) and `\eOA`/`\eOB`
(application cursor-key mode, used by tmux). Ctrl-P/Ctrl-N stay plain history
and Ctrl-R stays reverse search. PageUp/PageDown jump to the oldest/newest
entry.

`~/.inputrc` starts with `$include /etc/inputrc`, so the distribution's key
bindings and completion settings remain in place and only the overrides below
that line apply.

### History

`HISTSIZE`/`HISTFILESIZE` are 200k, `HISTCONTROL=ignoreboth:erasedups` drops
duplicates and space-prefixed commands, and `HISTTIMEFORMAT` adds timestamps.
`shopt -s histappend` plus a `history -a` in `PROMPT_COMMAND` means each
command is appended as it is entered, so a crashed terminal loses nothing.

### Prompt

`__update_prompt` builds a two-line `PS1`: user/host, path, git branch with
dirty/stash/untracked/upstream markers (via `__git_ps1`), and a red `✘ N`
when the previous command failed. The `\[\e]0;...\a\]` prefix sets the tab
title. A `__prompt_first` guard suppresses the exit status of startup
commands on the first prompt.

The prompt uses literal glyphs (`❯`, `╭`, `╰`, `─`, `✘`) and `\[...\]`
around every escape sequence so readline computes the cursor position
correctly.

### fzf

The `fzf` block exports a consistent look (`FZF_DEFAULT_OPTS`), uses ripgrep
for file discovery when available (falling back to `find`), and loads fzf's
shell integration. Newer fzf (>= 0.48) provides `fzf --bash`; older packages
ship `key-bindings.bash`, which `.bashrc` looks for in
`~/.local/share/fzf/`, `/usr/share/doc/fzf/examples/` and
`/usr/share/fzf/`. Ctrl-T, Ctrl-R and Alt-C only work after the integration
is loaded; if fzf is absent the whole block is skipped.

### fd, bat and zoxide

Step 10 installs `fd-find`, `bat` and `zoxide`. Ubuntu exposes the binaries as
`fdfind` and `batcat`, so `.bash_aliases` defines `fd` and `bat` aliases only
when the binaries exist and no real command already owns the name. The old
battery-status alias `bat` was renamed to `batt` to avoid the conflict.
`zoxide init bash` runs in `.bashrc` when `zoxide` is installed, providing
`z` and `zi` for smart directory jumping.

```bash
type fd bat z                     # aliases/functions loaded in a new shell
fd -e rs src                      # find Rust files under src
bat ~/.bashrc                     # syntax-highlighted pager
z project                         # jump to a frequently used directory
```

### mba-similar

`mba-similar FILE` is a local, read-only similar-file finder:

```bash
mba-similar ~/Downloads/photo.jpg
mba-similar --recursive --limit 300 --min-score 70 project/src/main.py
mba-similar --rofi ~/Downloads/screenshot.png
```

It reports:

- images: perceptual **dHash** similarity percentage (resized/recompressed images score high)
- text/source: token 3-shingle **Jaccard** similarity percentage
- exact copies: **SHA-256** duplicate (100%)

Scanning defaults to the query file's directory; `--recursive` walks subfolders
(skipping `.git`, `.cache`, `node_modules`, `__pycache__`, `.local`), `--limit`
caps candidates (default 200), `--max-size` caps per-file size (default 32 MB),
and `--min-score` filters results (default 65%). JSON output is available with
`--json`; `--rofi` shows the matches in rofi and opens the selected result.
Nothing is uploaded or modified, and no files are deleted.

### tmux

`tmux-256color` plus RGB support, 50k scrollback, mouse and focus events,
one-based windows/panes, renumbering, clipboard integration, vi copy mode and
a dark status bar. Splits open in the current pane's directory. The prefix is
C-a; `prefix + r` reloads the file.

### Pager and colours

`less` keeps colours (`-FRX`), `LESS_TERMCAP_*` colours man pages,
`dircolors` colours `ls`, and `lesspipe` teaches `less` to read archives and
documents. `LESSHISTFILE=-` avoids writing `~/.lesshst`.

## Portability notes

- bash 4.4+ (readline 7) for all readline settings; no zsh, plugin manager
  or framework required.
- Prompt glyphs are `❯`, `╭`, `╰`, `─`, `✘`. DejaVu Sans Mono and most modern
  monospace fonts have them; if a font does not, replace them with ASCII.
- `PATH` and `MANPATH` prefer `~/.local/bin` and `~/.local/share/man`; the
  trailing colon in `MANPATH` keeps man-db's system defaults.
- `__git_ps1` comes from bash-completion. The fallback path
  `/usr/lib/git-core/git-sh-prompt` is Debian/Ubuntu specific.
- The tmux `terminal-features` line needs tmux >= 3.2. On older versions
  replace it with `set -ga terminal-overrides ",*256col*:Tc"`.
- The aliases at the end of `.bash_aliases` call helpers from this repo
  (`mba-bright`, `kbd-backlight`) and read laptop sensors; remove or adapt
  them on different hardware.
- Everything is per-user; only package installation needs root.

## Verify

```bash
bind -p | grep -c history-search     # 4
type -t fzf                          # "file" when fzf is installed
bind -X | grep -c fzf                # >= 1 once the integration is loaded
man -w fzf                           # resolves the man page
tmux -L verify -f ~/.tmux.conf new-session -d -x 100 -y 30 && tmux -L verify kill-server
xfconf-query -c xfce4-terminal -p /scrolling-lines
```

Interactive check: run a few commands, then type a prefix and press Up; the
first match should appear, and a second Up should keep searching. Ctrl-R
should open fzf. Run `false` and check the prompt shows `✘ 1`. `source
~/.bashrc` must print no readline or syntax errors.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| Up/Down still cycles the whole history | old tab or `.inputrc` not read: open a new tab, or `bind -f ~/.inputrc`; verify with `bind -p` |
| `readline: ... could not set value` at startup | readline treats text after a value as part of it: keep comments on their own lines |
| Prompt shows `?` or boxes | font lacks the glyphs: install DejaVu Sans Mono, or replace the characters |
| Ctrl-R is the old reverse search | fzf missing or not loaded: `command -v fzf`, then `source ~/.bashrc` |
| Colours look wrong in tmux | `$TERM` must be `tmux-256color`; tmux < 3.2 needs the `terminal-overrides` form |
| Scrollback still 1000 lines | xfconf applies to new tabs/windows only |

## Revert

Restore the files from the backup step 60 created, or remove the symlinks and
restore the previous dotfiles. For the terminal setting:

```bash
xfconf-query -c xfce4-terminal -p /scrolling-lines -s 1000
```

Open a new terminal afterwards.
