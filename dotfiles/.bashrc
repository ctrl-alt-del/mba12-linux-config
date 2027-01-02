# ~/.bashrc - managed by mba12-linux-config (source: dotfiles/.bashrc).
# Edit the repo copy, not this file.
# ---------------------------------------------------------------------------
# Design notes
#   * Everything here works with what a stock Mint/Ubuntu install provides
#     (bash, git, bash-completion). Optional tools are detected at runtime.
#   * Readline behaviour (Up/Down history search, completion, colours) lives
#     in ~/.inputrc — that is the file readline actually reads.
#   * Apply changes to the current shell with:  source ~/.bashrc
# ---------------------------------------------------------------------------

# If not running interactively, don't do anything.
case $- in
    *i*) ;;
      *) return;;
esac

# ---------------------------------------------------------------------------
# PATH — user-local binaries first (~/.local/bin holds fzf and friends)
# ---------------------------------------------------------------------------
if [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
    PATH="$HOME/.local/bin:$PATH"
fi
# OpenCode v2 CLI — the official installer drops a native binary (plus an
# `opencode2` shim) into ~/.opencode/bin.  Keep it below ~/bin and
# ~/.local/bin so local overrides still win.
if [[ -d "$HOME/.opencode/bin" && ":$PATH:" != *":$HOME/.opencode/bin:"* ]]; then
    PATH="$HOME/.opencode/bin:$PATH"
fi
if [[ -d "$HOME/bin" && ":$PATH:" != *":$HOME/bin:"* ]]; then
    PATH="$HOME/bin:$PATH"
fi
export PATH

# User-local man pages (fzf installs its page there).  A trailing colon keeps
# man-db's default system path, so `man ls` keeps working.
if [[ -z ${MANPATH:-} ]]; then
    MANPATH="$HOME/.local/share/man:"
elif [[ ":$MANPATH:" != *":$HOME/.local/share/man:"* ]]; then
    MANPATH="$HOME/.local/share/man:$MANPATH"
fi
export MANPATH

# ---------------------------------------------------------------------------
# History
# ---------------------------------------------------------------------------
# ignoreboth = ignore duplicate lines and lines starting with a space
# erasedups  = remove older duplicates when a command is repeated
HISTCONTROL=ignoreboth:erasedups

# A deep history is what makes Up/Down search actually useful.
HISTSIZE=200000
HISTFILESIZE=200000

# Timestamps in `history` output (and in the history file).
HISTTIMEFORMAT='%F %T '

# Append to the history file instead of overwriting it. PROMPT_COMMAND below
# flushes each command immediately, so a crashed terminal loses nothing.
shopt -s histappend

# ---------------------------------------------------------------------------
# Shell behaviour
# ---------------------------------------------------------------------------
shopt -s checkwinsize             # keep LINES/COLUMNS correct after a resize
shopt -s cdspell dirspell         # "cd /usr/lcoal" -> suggests the right path
shopt -s globstar                 # ** expands to files in all subdirectories
shopt -s cmdhist                  # store multi-line commands as one entry
shopt -s no_empty_cmd_completion  # bare <TAB> doesn't list the whole history
shopt -s autocd                   # typing a directory name cd's into it

# ---------------------------------------------------------------------------
# Completion (bash-completion package)
# ---------------------------------------------------------------------------
if ! shopt -oq posix && [[ -z ${BASH_COMPLETION_VERSINFO:-} ]]; then
    if [[ -r /usr/share/bash-completion/bash_completion ]]; then
        . /usr/share/bash-completion/bash_completion
    elif [[ -r /etc/bash_completion ]]; then
        . /etc/bash_completion
    fi
fi

# ---------------------------------------------------------------------------
# Pager: keep colours, keep man pages readable
# ---------------------------------------------------------------------------
if [[ -x /usr/bin/lesspipe ]]; then
    eval "$(SHELL=/bin/sh lesspipe)"
fi

export PAGER=less
export EDITOR="${EDITOR:-vim}"
export VISUAL="$EDITOR"
export LESS='-FRX'
export LESSHISTFILE='-'   # don't litter the home directory with ~/.lesshst

# Coloured man pages (bold headings, underlined arguments)
export LESS_TERMCAP_mb=$'\e[1;31m'          # begin blink
export LESS_TERMCAP_md=$'\e[1;36m'          # begin bold
export LESS_TERMCAP_me=$'\e[0m'             # reset
export LESS_TERMCAP_so=$'\e[01;44;33m'      # begin standout (search hits)
export LESS_TERMCAP_se=$'\e[0m'             # end standout
export LESS_TERMCAP_us=$'\e[1;32m'          # begin underline
export LESS_TERMCAP_ue=$'\e[0m'             # end underline

# ---------------------------------------------------------------------------
# Coloured file listings (dircolors); aliases themselves live in ~/.bash_aliases
# ---------------------------------------------------------------------------
if [[ -x /usr/bin/dircolors ]]; then
    if [[ -r $HOME/.dircolors ]]; then
        eval "$(dircolors -b "$HOME/.dircolors")"
    else
        eval "$(dircolors -b)"
    fi
fi

# ---------------------------------------------------------------------------
# Aliases
# ---------------------------------------------------------------------------
[[ -f $HOME/.bash_aliases ]] && . "$HOME/.bash_aliases"

# ---------------------------------------------------------------------------
# Prompt — two lines, git-aware, shows the exit status of the last command
# ---------------------------------------------------------------------------
# git's prompt helper (__git_ps1) ships with bash-completion; source it
# directly as a fallback in case bash-completion is disabled.
if ! declare -F __git_ps1 >/dev/null 2>&1 && [[ -r /usr/lib/git-core/git-sh-prompt ]]; then
    . /usr/lib/git-core/git-sh-prompt
fi

GIT_PS1_SHOWDIRTYSTATE=1       # * unstaged changes, + staged changes
GIT_PS1_SHOWSTASHSTATE=1       # $ stash present
GIT_PS1_SHOWUNTRACKEDFILES=1   # % untracked files
GIT_PS1_SHOWUPSTREAM="auto"    # ↑n ↓n relative to upstream
GIT_PS1_SHOWCONFLICTSTATE=1    # |MERGING, |REBASE, ... (git >= 2.23)

# Palette. \[...\] marks the sequences as zero-width so readline can compute
# the cursor position correctly.
__c_reset='\[\e[0m\]'
__c_gray='\[\e[0;90m\]'
__c_user='\[\e[1;32m\]'
__c_host='\[\e[1;36m\]'
__c_path='\[\e[1;34m\]'
__c_git='\[\e[0;35m\]'
__c_err='\[\e[1;31m\]'
__c_prompt='\[\e[1;32m\]'
[[ ${EUID} -eq 0 ]] && __c_user='\[\e[1;31m\]'   # root gets a red user name

# Don't report the exit status of a startup command on the very first prompt.
: "${__prompt_first:=1}"

__update_prompt() {
    local exit_code=$?
    local branch='' ps1=''

    if (( __prompt_first )); then
        exit_code=0
        __prompt_first=0
    fi

    # Crash-safe history: write every new command as soon as it is run.
    history -a 2>/dev/null

    if declare -F __git_ps1 >/dev/null 2>&1; then
        branch=$(__git_ps1 '%s')
    fi

    # Set the terminal/tab title as well.
    ps1="\[\e]0;\u@\h: \w\a\]"
    ps1+="${__c_gray}╭─${__c_reset} "
    ps1+="${__c_user}\u${__c_gray}@${__c_reset}${__c_host}\h${__c_reset}  "
    ps1+="${__c_path}\w${__c_reset}"
    [[ -n $branch ]] && ps1+="  ${__c_git}${branch}${__c_reset}"
    if (( exit_code != 0 )); then
        ps1+="  ${__c_err}✘ ${exit_code}${__c_reset}"
    fi
    ps1+="\n${__c_gray}╰─${__c_reset}${__c_prompt}❯${__c_reset} "

    PS1=$ps1
}

PROMPT_COMMAND=__update_prompt

PS2="${__c_gray}> ${__c_reset}"

# ---------------------------------------------------------------------------
# fzf — fuzzy history search on Ctrl-R, file finder on Ctrl-T, cd on Alt-C
# ---------------------------------------------------------------------------
if command -v fzf >/dev/null 2>&1; then
    export FZF_DEFAULT_OPTS="--height=60% --layout=reverse --border=rounded --info=inline --prompt='❯ ' --pointer='▶' --marker='✓'"

    if command -v rg >/dev/null 2>&1; then
        export FZF_DEFAULT_COMMAND='rg --files --hidden --follow --glob "!.git/*"'
    else
        export FZF_DEFAULT_COMMAND='find . -type f -not -path "./.git/*"'
    fi

    export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
    export FZF_CTRL_T_OPTS='--height=80% --border=rounded'
    export FZF_CTRL_R_OPTS='--height=80% --border=rounded'
    export FZF_ALT_C_OPTS='--height=60% --border=rounded'

    # fzf >= 0.48 ships its shell integration behind `--bash`; older
    # packages only ship key-bindings.bash.  Check the usual locations so a
    # plain `apt install fzf` also works (Debian/Ubuntu keep it under doc/).
    if fzf --bash >/dev/null 2>&1; then
        eval "$(fzf --bash)"
    else
        for _fzf_bindings in \
            "$HOME/.local/share/fzf/key-bindings.bash" \
            /usr/share/doc/fzf/examples/key-bindings.bash \
            /usr/share/fzf/key-bindings.bash; do
            if [[ -r $_fzf_bindings ]]; then
                . "$_fzf_bindings"
                break
            fi
        done
        unset _fzf_bindings
    fi
fi

# ---------------------------------------------------------------------------
# zoxide — smarter cd (optional, installed by step 10)
# ---------------------------------------------------------------------------
if command -v zoxide >/dev/null 2>&1; then
    eval "$(zoxide init bash)"
fi

# ---------------------------------------------------------------------------
# nvm (Node version manager) — keep at the end, it is the slowest part
# ---------------------------------------------------------------------------
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && . "$NVM_DIR/bash_completion"
