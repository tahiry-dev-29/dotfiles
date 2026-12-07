#!/usr/bin/env bash
# Git Tools - Terminal UI & FZF Integration
set -euo pipefail

require_fzf() {
  if ! command -v fzf >/dev/null 2>&1; then
    log_err "fzf is required for the interactive UI but is not installed."
    return 1
  fi
  return 0
}

ui_select() {
  local prompt="$1"
  local header="$2"
  local expect_keys="$3"
  local preview_cmd="$4"
  local delimiter="${5:-$'\t'}"
  local with_nth="${6:-}"
  local multi="${7:-false}"
  local preview_window="${8:-right:50%:wrap}"

  local -a fzf_opts=(
    --ansi
    --reverse
    --height=100%
    --prompt="$prompt"
    --header="$header"
    --expect="$expect_keys"
    --delimiter="$delimiter"
    --bind="ctrl-/:toggle-preview"
  )

  [[ -n "$with_nth" ]] && fzf_opts+=(--with-nth="$with_nth")
  [[ "$multi" == "true" ]] && fzf_opts+=(--multi)
  [[ -n "$preview_cmd" ]] && fzf_opts+=(--preview="$preview_cmd" --preview-window="$preview_window")

  local result
  result="$(fzf "${fzf_opts[@]}")" || return 1
  printf '%s\n' "$result"
}

ui_pause() {
  [[ "${GIT_TOOLS_NON_INTERACTIVE:-0}" == "1" ]] && return 0
  printf '\n%sPress Enter to continue...%s' "$C_DIM" "$C_RESET"
  read -r _ </dev/tty || true
}

ui_preview_action() {
  local action_title="$1"
  local command_preview="$2"

  printf '\n%s╔══════════════════════════════════════════════════════╗%s\n' "$C_CYAN" "$C_RESET"
  printf '%s║ Action: %-44s ║%s\n' "$C_CYAN" "$action_title" "$C_RESET"
  printf '%s║ Command:                                             ║%s\n' "$C_CYAN" "$C_RESET"
  printf '%s║   %-48s ║%s\n' "$C_DIM" "$command_preview" "$C_RESET"
  printf '%s╚══════════════════════════════════════════════════════╝%s\n' "$C_CYAN" "$C_RESET"
}
