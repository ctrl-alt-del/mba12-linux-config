# ~/.bash_aliases - managed by mba12-linux-config (source: dotfiles/.bash_aliases).
# Aliases sourced by ~/.bashrc. Keep this file small and predictable; every
# alias here is reversible.

# --- navigation -------------------------------------------------------------
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias .....='cd ../../../..'

# --- listing ----------------------------------------------------------------
alias ls='ls --color=auto'
alias l='ls -CF'
alias la='ls -A'
alias ll='ls -alFh --group-directories-first'
alias lt='ls -alFht --group-directories-first'

# --- text / output ----------------------------------------------------------
alias grep='grep --color=auto'
alias egrep='egrep --color=auto'
alias fgrep='fgrep --color=auto'
alias diff='diff --color=auto'
alias df='df -h'
alias du='du -h'
alias free='free -h'
alias ip='ip -color=auto'

# --- safer file operations --------------------------------------------------
alias cp='cp -i'
alias mv='mv -i'
alias rm='rm -I'

# --- quality of life --------------------------------------------------------
alias sudo='sudo '                     # allow aliases after sudo (sudo ll)
alias reload='source ~/.bashrc'        # reload shell configuration
alias path='echo "$PATH" | tr ":" "\n"'
alias ports='ss -tulpn'

# --- device-specific helpers ------------------------------------------------
alias update='sudo apt update && sudo apt full-upgrade'
alias clean='sudo apt autoremove --purge && sudo apt clean'
alias temp='sensors | grep -E "Core|Package|Exhaust|TC[0-9]"'
alias fan='cat /sys/devices/platform/applesmc.768/fan1_input'
alias batt='upower -i "$(upower -e | grep BAT)" | grep -E "state|percentage|capacity|time to"'
alias bup='mba-bright up'
alias bdown='mba-bright down'
alias kbdup='kbd-backlight up'
alias kbddown='kbd-backlight down'

# --- optional modern CLI tools ----------------------------------------------
# Ubuntu installs fd-find and bat as `fdfind` / `batcat`; expose the usual
# names when the package is present. `batt` above is the battery helper.
if command -v fdfind >/dev/null 2>&1 && ! command -v fd >/dev/null 2>&1; then
    alias fd='fdfind'
fi
if command -v batcat >/dev/null 2>&1 && ! command -v bat >/dev/null 2>&1; then
    alias bat='batcat'
fi
