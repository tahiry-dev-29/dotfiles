# ==============================================================================
# CONFIGURATION ZSH PRO 2026 - TAHIRY (Architect Edition)
# ==============================================================================

# Suppress Powerlevel10k instant prompt console I/O warning — must be set BEFORE instant prompt is sourced
typeset -g POWERLEVEL9K_INSTANT_PROMPT=quiet

# 1. INSTANT PROMPT (Speed ⚡)
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# 2. SYSTEM ENV
export TERM="xterm-256color"
export COLORTERM="truecolor"
export LANG="en_US.UTF-8"
export PATH="$HOME/.local/bin:$PATH"

# 3. PREZTO & PLUGINS
[[ -s "${ZDOTDIR:-$HOME}/.zprezto/init.zsh" ]] && source "${ZDOTDIR:-$HOME}/.zprezto/init.zsh"

if [ -f ~/.zsh/zsh-autosuggestions/zsh-autosuggestions.zsh ]; then
    source ~/.zsh/zsh-autosuggestions/zsh-autosuggestions.zsh
    export ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=8"
    export ZSH_AUTOSUGGEST_STRATEGY=(history completion)
    bindkey '^ ' autosuggest-accept
fi

[[ -f ~/.zsh/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] && source ~/.zsh/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh


# 5. LANGUAGE & RUNTIME
# NVM
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

# NVM auto-use: switch Node version automatically when entering a dir with .nvmrc
autoload -U add-zsh-hook
_nvm_auto_use() {
  local nvmrc_path
  nvmrc_path="$(nvm_find_nvmrc)"
  if [[ -n "$nvmrc_path" ]]; then
    local nvmrc_node_version
    nvmrc_node_version=$(nvm version "$(cat "${nvmrc_path}")")
    if [[ "$nvmrc_node_version" == "N/A" ]]; then
      nvm install
    elif [[ "$nvmrc_node_version" != "$(nvm version)" ]]; then
      nvm use --silent
    fi
  elif [[ -n "$(PWD=$OLDPWD nvm_find_nvmrc)" ]] && [[ "$(nvm version)" != "$(nvm version default)" ]]; then
    nvm use default --silent
  fi
}
add-zsh-hook chpwd _nvm_auto_use
_nvm_auto_use >/dev/null 2>&1  # run once on shell startup (suppress output)

# PNPM
export PNPM_HOME="$HOME/.local/share/pnpm"
case ":$PATH:" in *":$PNPM_HOME:"*) ;; *) export PATH="$PNPM_HOME/bin:$PATH" ;; esac

# BUN
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"
[ -s "$HOME/.bun/_bun" ] && source "$HOME/.bun/_bun"

# FLUTTER/ANDROID
export FLUTTER_HOME="$HOME/development/flutter"
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$PATH:$FLUTTER_HOME/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin"

# 6. AI / API KEYS
# ⚠️  NEVER commit API keys here — add them to ~/.zsh_local (not versioned)
# Example ~/.zsh_local:
#   export GOOGLE_GENERATIVE_AI_API_KEY="your-key"
#   export OPENAI_API_KEY="your-key"
#   export ANTHROPIC_API_KEY="your-key"

# 7. PRODUCTIVITY TOOLS
if command -v ng >/dev/null; then source <(ng completion script); fi
if command -v zoxide >/dev/null; then eval "$(zoxide init zsh)"; fi

# 8. THEME
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh
[[ -f ~/powerlevel10k/powerlevel10k.zsh-theme ]] && source ~/powerlevel10k/powerlevel10k.zsh-theme

# 9. TTY
[[ -t 0 ]] && stty -ixon

. "$HOME/.local/share/../bin/env"

# 10. HISTORY
HISTSIZE=100000
SAVEHIST=100000
HISTFILE=~/.zsh_history
setopt INC_APPEND_HISTORY
setopt SHARE_HISTORY

# 10. ALIASES (loaded last — after all runtimes & tools are ready)
[[ -f ~/.zsh_aliases ]] && source ~/.zsh_aliases



# 11. LOCAL OVERRIDES (Private configs)
[[ -f ~/.zsh_local ]] && source ~/.zsh_local

# Google Cloud SDK (optional — only loaded if installed)
[[ -f "$HOME/google-cloud-sdk/path.zsh.inc" ]] && source "$HOME/google-cloud-sdk/path.zsh.inc"
[[ -f "$HOME/google-cloud-sdk/completion.zsh.inc" ]] && source "$HOME/google-cloud-sdk/completion.zsh.inc"

# opencode
[[ -d "$HOME/.opencode/bin" ]] && export PATH="$HOME/.opencode/bin:$PATH"

# supercode
[[ -d "$HOME/.supercode/bin" ]] && export PATH="$HOME/.supercode/bin:$PATH"

# Herdr (terminal workspace manager for AI coding agents)
# Binary installed to ~/.local/bin/herdr via https://herdr.dev/install.sh
# ~/.local/bin is already in PATH above.
# HERDR_ENV=1 is injected by Herdr itself on managed panes — do NOT export here.

# mimocode
export PATH=/home/tahiry/.mimocode/bin:$PATH

# Added by cua-driver-rs installer — see https://github.com/trycua/cua
export PATH="/home/tahiry/.local/bin:$PATH"

# Added by cua-driver-rs installer — see https://github.com/trycua/cua
export PATH="/home/tahiry/.local/bin:$PATH"
