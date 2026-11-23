SHELL := /bin/bash

.PHONY: help check status dry-run apply list init clean

help:
	@printf 'mba12-linux-config\n\n'
	@printf '  make check     run offline tests (syntax, shellcheck, sandboxed dry run)\n'
	@printf '  make status    show hardware state vs. repo expectations\n'
	@printf '  make dry-run   show what --apply would change (default mode)\n'
	@printf '  make apply     apply the configuration (asks for sudo)\n'
	@printf '  make list      list installer steps\n'
	@printf '  make init      git init + first commit (needs git)\n'

check:
	@bash tests/run.sh

status:
	@bash bin/mba-config status

dry-run:
	@bash install.sh

apply:
	@bash install.sh --apply

list:
	@bash install.sh --list

init:
	@command -v git >/dev/null 2>&1 || { printf 'git is not installed: sudo apt install git\n'; exit 1; }
	@git init -b main
	@git add -A
	@git commit -m "mba12-linux-config: initial import" || true
	@printf 'Initialised repository on branch main.\n'

clean:
	@find . -name '*.log' -o -name '*.tmp' | xargs -r rm -f
