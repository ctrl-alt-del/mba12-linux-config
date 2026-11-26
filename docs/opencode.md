# OpenCode v2 CLI: package names, native install, PATH

OpenCode v2 is not in apt and not under the npm name you would guess. This
note records what the packages actually are, why the CLI is installed as a
native binary here, and how the shell finds it.

## Package names

| Name | What it is | Version when checked |
| --- | --- | --- |
| `opencode` | does not exist on npm (404) | – |
| `opencode-ai` | the v1 CLI, still published | 1.19.6 |
| `@opencode/cli` | the v2 launcher; a postinstall picks the native binary | 2.4.2 |

So `npm install -g opencode` cannot produce v2, and an install that lands on
1.x came from the v1 name. v2 is `@opencode/cli`, but the vendor's primary
distribution is a standalone binary, not npm.

## Install

```bash
curl -fsSL https://opencode.ai/v2/install | bash
```

The script writes `~/.opencode/bin/opencode` plus an `opencode2` shim, and by
default appends `export PATH=$HOME/.opencode/bin:$PATH` to the first shell rc
file it finds. The rc files here are symlinks into `dotfiles/`, so the
installer is run with `--no-modify-path` and the PATH entry is maintained in
the repo instead. The install is per-user; no `sudo`.

The script inspects the CPU: x86-64 hosts without AVX2 (this laptop) get the
`-baseline` build, musl systems the `-musl` build. There is no separate
"opencode2" download; `opencode2` is a shim that executes the same binary,
kept for scripts that still spell the old name.

## PATH

`dotfiles/.profile` and `dotfiles/.bashrc` both add `~/.opencode/bin`, after
`~/.local/bin` and `~/bin` so user-local overrides still win:

```sh
if [ -d "$HOME/.opencode/bin" ]; then
  PATH="$HOME/.opencode/bin:$PATH"
  export PATH
fi
```

`.profile` covers login and non-interactive shells (`.bashrc` returns early
when non-interactive); `.bashrc` covers interactive terminals that are not
login shells.

## Completions

The binary prints its own bash completion:

```bash
opencode --completions bash > ~/.local/share/bash-completion/completions/opencode
```

bash-completion lazy-loads that directory, so `.bashrc` needs no change; the
completion appears the first time a command is completed.

## Verify

```bash
opencode --version                  # v2.x
opencode2 --version                 # same binary through the shim
bash -lc 'command -v opencode'      # login shell sees it
```

Then `opencode auth login` (or `/connect` in the TUI) once to pick a provider;
free models are included.

## Update and remove

```bash
opencode upgrade          # or: opencode upgrade 2.4.2
opencode uninstall        # removes the binary; keeps sessions and config
```

## npm instead

The vendor also publishes the v2 launcher to npm:

```bash
npm install -g @opencode/cli
```

Its postinstall selects the platform package, so install scripts must be
enabled (pnpm and bun need `--allow-build=@opencode/cli`). The catch here is
nvm: global packages live under the active Node version, so the command
disappears after `nvm use` switches versions. The native install has no Node
dependency, which is why the dotfiles assume it.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `npm install -g opencode` gives 1.x or 404 | wrong package name: v1 is `opencode-ai`, v2 is `@opencode/cli` |
| `opencode: command not found` in a script or ssh command | non-login, non-interactive shell; use `bash -lc`, or set `PATH` in the calling environment |
| `opencode` resolves to an old copy | `npm ls -g opencode-ai`, remove it; check `type -a opencode` |
| Completion does nothing | the file is lazy-loaded: press Tab once more, or `source ~/.local/share/bash-completion/completions/opencode` |
| A new shell after `nvm use` loses opencode | it was installed with npm into the old Node version; use the native script instead |
