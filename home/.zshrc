# === P10K ===
# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# === Basic Zsh Options ===
HISTFILE=~/.zsh_history
HISTSIZE=50000
SAVEHIST=50000
setopt INC_APPEND_HISTORY
setopt SHARE_HISTORY
setopt HIST_EXPIRE_DUPS_FIRST
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_ALL_DUPS
setopt HIST_FIND_NO_DUPS
setopt HIST_SAVE_NO_DUPS
setopt HIST_REDUCE_BLANKS
setopt HIST_VERIFY

# === Keybinds ===
bindkey -e  # explicit emacs keymap; EDITOR=nvim otherwise flips zsh into viins
autoload -U up-line-or-beginning-search
autoload -U down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey "^[[A" up-line-or-beginning-search # Up
bindkey "^[[B" down-line-or-beginning-search # Down

# Modern completion
autoload -Uz compinit && compinit
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'  # case-insensitive

# === Plugins (fast, direct load) ===
source ~/.zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh

# Syntax highlighting (defer-loaded internally)
source ~/.zsh/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh

# zsh-autosuggestions
command -v brew >/dev/null && source "$(brew --prefix)/share/zsh-autosuggestions/zsh-autosuggestions.zsh"

# === PATH & Environment ===
export PATH="$HOME/bin:/opt/homebrew/bin:$PATH"
export PATH="$PATH:$HOME/.local/bin"

# EDITOR, Pi, ImageMagick and lazygit settings live in ~/.zshenv.

# === pnpm ===
# pnpm self-update writes into PNPM_HOME and relinks $PNPM_HOME/pnpm. Without
# this on PATH the update is orphaned and an older global pnpm keeps winning.
export PNPM_HOME="$HOME/Library/pnpm"
export PATH="$PNPM_HOME:$PATH"

# === Lazy Load NVM ===
_path_add_default_node
unfunction _path_add_default_node

# nvm itself stays lazy — only sourced when you actually call it
# (version switching, installs).
nvm() {
  unset -f nvm
  [ -s "/opt/homebrew/opt/nvm/nvm.sh" ] && \. "/opt/homebrew/opt/nvm/nvm.sh"
  [ -s "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm" ] && \. "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm"
  # Linux: nvm's own installer puts it in NVM_DIR.
  [ -s "$NVM_DIR/nvm.sh" ] && ! typeset -f nvm >/dev/null && \. "$NVM_DIR/nvm.sh"
  nvm "$@"
}

# === Other Tool Activations ===
[[ -f "$HOME/.langflow/uv/env" ]] && source "$HOME/.langflow/uv/env"
[[ -f "$HOME/.local/bin/env" ]] && source "$HOME/.local/bin/env"

# === Aliases ===
alias c='clear'
alias ls='ls --color=auto'
alias la='ls -la'
alias ll='ls -l'
alias vim='nvim'
alias ..='cd ..'
alias ...='cd ../..'

# yazi: `y` browses, and quitting with q leaves the shell in yazi's last
# directory (Q quits without moving). Official wrapper from yazi's quick start.
function y() {
  local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
  command yazi "$@" --cwd-file="$tmp"
  IFS= read -r -d '' cwd < "$tmp"
  [ "$cwd" != "$PWD" ] && [ -d "$cwd" ] && builtin cd -- "$cwd"
  command rm -f -- "$tmp"
}

# alt-y: yazi from the prompt, the same q/Q as `y`. The cd runs as a command line, so the
# prompt, zoxide and kitty's cwd (the sidebar) update; a half-typed line comes back after it.
_yazi_cd_key() {
  local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
  command yazi --cwd-file="$tmp" </dev/tty
  IFS= read -r -d '' cwd < "$tmp"
  command rm -f -- "$tmp"
  if [[ -n $cwd && $cwd != $PWD && -d $cwd ]]; then
    zle push-line
    BUFFER="builtin cd -- ${(q)cwd}"
    zle accept-line
  else
    zle reset-prompt
  fi
}
zle -N _yazi_cd_key
bindkey '\ey' _yazi_cd_key

# === Load P10K ===
source ~/.zsh/plugins/powerlevel10k/powerlevel10k.zsh-theme

# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# Shell colours as ANSI indexes (LS_COLORS, suggestions, syntax highlighting, prompt), so they
# follow the kitty theme. After the plugins and ~/.p10k.zsh, whose defaults they replace.
[[ ! -f ~/.zsh-colors.zsh ]] || source ~/.zsh-colors.zsh

export PATH=$PATH:/Users/anshulj/.spicetify
export PATH="/Users/anshulj/.bun/bin:$PATH"

# >>> termium >>>
case ":$PATH:" in *:"$HOME/.local/bin":*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
# <<< termium <<<

# worktrunk: lets `wt switch` cd into the worktree it opens.
command -v wt >/dev/null && eval "$(wt config shell init zsh)"

# alt-c: fuzzy cd with fzf's own widget (fzf --zsh, key bindings only): `.` and `..`
# first, then this folder's own folders, then zoxide's ranked folders, then folders 2 to 3
# deep. zoxide's paths under this folder are shown relative, so none is listed twice. The
# empty CTRL_T and CTRL_R commands keep zsh's own ctrl-t and ctrl-r.
if (( $+commands[fzf] )); then
  FZF_CTRL_T_COMMAND= FZF_CTRL_R_COMMAND=
  FZF_ALT_C_COMMAND='{ printf "%s\n" . ..; fd --type d --hidden --exclude .git --max-depth 1; zoxide query -l; fd --type d --hidden --exclude .git --min-depth 2 --max-depth 3; } 2>/dev/null | awk -v p="$PWD/" '"'"'{ if ($0 "/" == p) next; if (index($0, p) == 1) $0 = substr($0, length(p) + 1); k = $0; sub(/\/$/, "", k); if (k == "") k = "/"; if (!seen[k]++) print k }'"'"
  FZF_ALT_C_OPTS="--scheme=path --height=60% --layout=reverse --border=rounded --prompt='cd> ' --preview='ls -1Gp {} | head -60'"
  source <(fzf --zsh 2>/dev/null | sed -n '1,/^### end: key-bindings.zsh ###/p')
fi

# Pi Roam's terminal on a Mac: Option+Y and Option+C arrive as the characters
# ¥ and ç, Option+Left and Right as these sequences. Neither character can be
# typed at the prompt any more.
bindkey '¥' _yazi_cd_key
(( $+widgets[fzf-cd-widget] )) && bindkey 'ç' fzf-cd-widget
bindkey '^[[1;3D' backward-word
bindkey '^[[1;3C' forward-word

# zoxide: `z foo` jumps to the highest-ranked directory matching foo, `zi`
# picks interactively with fzf. Its init must come last: it hooks chpwd and
# wraps completion, so anything sourced after it can undo that.
eval "$(zoxide init zsh)"
