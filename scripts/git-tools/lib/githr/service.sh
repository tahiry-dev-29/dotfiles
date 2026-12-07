#!/usr/bin/env bash
# Read-oriented data adapters for githr. Mutations delegate to shared services.
set -euo pipefail

githr_context_rows() {
  local root="$1" context="$2" branch="${3:-}"
  case "$context" in
    STATUS)
      git -C "$root" status --short --branch
      ;;
    HISTORY)
      [[ -n "$branch" ]] || branch="$(git -C "$root" branch --show-current 2>/dev/null || git -C "$root" rev-parse --short HEAD)"
      commit_list "$root" 500 "$branch"
      ;;
    WORKTREES)
      worktree_list "$root"
      ;;
    BRANCHES)
      branch_list "$root" "" "ALL"
      ;;
  esac
}

# Extended PR projection for githr.
githr_list_prs() {
  local root="$1" repo_id
  repo_id="$(basename "$root")"
  _gh_cache_exec "githr_prs_${repo_id}" gh -R "$(git -C "$root" remote get-url origin)" pr list --state all \
    --limit 30 --json number,title,author,headRefName,baseRefName,statusCheckRollup,state \
    --jq '.[] | [
      .number, .title, (.author.login // "unknown"), .headRefName, .baseRefName,
      (if .statusCheckRollup == null or (.statusCheckRollup | length == 0) then "no-ci"
       elif [ .statusCheckRollup[]? | select(.conclusion != "SUCCESS" and .conclusion != "NEUTRAL") ] | length > 0 then "FAIL"
       else "PASS" end), .state
    ] | @tsv' 2>/dev/null || true
}

githr_review_file() {
  local root="$1" path="$2" mode="${3:-inline}" renderer="${GITHR_DIFF_RENDERER:-}"
  local -a cmd=()
  if [[ -n "$renderer" ]]; then
    command -v "$renderer" >/dev/null 2>&1 || { log_err "Configured diff renderer is unavailable: $renderer"; return 1; }
  elif command -v delta >/dev/null 2>&1; then
    renderer=delta
  elif command -v less >/dev/null 2>&1; then
    renderer=less
  else
    log_err "Install delta or less to review diffs."
    return 1
  fi
  # The standard pager is a valid inline fallback if delta is unavailable.
  if [[ "$mode" == "side-by-side" && "$renderer" != "delta" ]]; then
    log_warn "delta is unavailable; showing the inline diff instead."
    mode=inline
  fi
  case "$renderer" in
    delta) cmd=(delta "--paging=${GITHR_DIFF_PAGING:-always}"); [[ "$mode" == "side-by-side" ]] && cmd+=(--side-by-side) ;;
    less) cmd=(less -R); [[ "$mode" == "side-by-side" ]] && log_warn "Side-by-side mode requires delta; showing inline diff." ;;
    *) cmd=("$renderer") ;;
  esac
  [[ "$path" != /* && "$path" != *$'\n'* ]] || { log_err 'Invalid repository-relative file path.'; return 2; }
  if git -C "$root" ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
    git -C "$root" -c color.ui=always diff HEAD --no-ext-diff --color=always -- "$path" | "${cmd[@]}"
  else
    local diff_status=0
    [[ -f "$root/$path" ]] || { log_err "File is no longer available: $path"; return 1; }
    git -C "$root" -c color.ui=always diff --no-index --no-ext-diff --color=always -- /dev/null "$root/$path" | "${cmd[@]}" || diff_status=$?
    [[ $diff_status -eq 0 || $diff_status -eq 1 ]]
  fi
}

githr_review_commit() {
  local root="$1" sha="$2" mode="${3:-inline}" renderer="${GITHR_DIFF_RENDERER:-delta}"
  local -a cmd=()
  if command -v "$renderer" >/dev/null 2>&1; then
    case "$renderer" in
    delta) cmd=(delta "--paging=${GITHR_DIFF_PAGING:-always}"); [[ "$mode" == "side-by-side" ]] && cmd+=(--side-by-side) ;;
      less) cmd=(less -R); [[ "$mode" == "side-by-side" ]] && log_warn 'Side-by-side mode requires delta; showing inline diff.' ;;
      *) cmd=("$renderer") ;;
    esac
  elif command -v less >/dev/null 2>&1; then renderer=less; cmd=(less -R)
  else log_err "Install delta or less to review diffs."; return 1
  fi
  if [[ "$mode" == "side-by-side" && "$renderer" != "delta" ]]; then
    log_warn 'delta is unavailable; showing the inline diff instead.'
    mode=inline
  fi
  git -C "$root" -c color.ui=always show --no-ext-diff --color=always --format=fuller "$sha" | "${cmd[@]}"
}

githr_copy() {
  local value="$1"
  if command -v wl-copy >/dev/null 2>&1; then printf %s "$value" | wl-copy
  elif command -v xclip >/dev/null 2>&1; then printf %s "$value" | xclip -selection clipboard
  elif command -v pbcopy >/dev/null 2>&1; then printf %s "$value" | pbcopy
  elif command -v clip.exe >/dev/null 2>&1; then printf %s "$value" | clip.exe
  else log_err "No clipboard utility found (wl-copy, xclip, pbcopy, clip.exe)."; return 1
  fi
}

githr_open_commit() {
  local root="$1" sha="$2" url repo full_sha
  repo="$(githr_github_repo "$root")" || { log_err 'GitHub remote not detected.'; return 1; }
  full_sha="$(git -C "$root" rev-parse --verify --quiet --end-of-options "$sha^{commit}")" || { log_err 'Invalid commit.'; return 1; }
  url="https://github.com/$repo/commit/$full_sha"
  githr_open_url "$url"
}

githr_open_branch() {
  local root="$1" branch="$2" repo url encoded
  repo="$(githr_github_repo "$root")" || { log_err 'GitHub remote not detected.'; return 1; }
  encoded="${branch//\//%2F}"
  url="https://github.com/$repo/tree/$encoded"
  githr_open_url "$url"
}

githr_github_repo() {
  local root="$1" remote url path
  remote="$(git -C "$root" config --get githr.githubRemote 2>/dev/null || true)"
  [[ -n "$remote" ]] || remote=origin
  url="$(git -C "$root" remote get-url "$remote" 2>/dev/null || true)"
  path="$url"
  path="${path#https://}"; path="${path#http://}"; path="${path#ssh://}"; path="${path#git://}"
  path="${path#*@}"; path="${path#github.com[:/]}"; path="${path#www.github.com/}"
  path="${path%.git}"; path="${path%/}"
  if [[ "$url" == *github.com* && "$path" =~ ^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$ ]]; then
    printf '%s/%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
  else return 1; fi
}

githr_open_url() {
  local url="$1"
  if command -v xdg-open >/dev/null 2>&1; then xdg-open "$url" >/dev/null 2>&1
  elif command -v open >/dev/null 2>&1; then open "$url"
  elif command -v gh >/dev/null 2>&1; then
    local path="${url#https://github.com/}" owner repo route
    owner="${path%%/*}"; path="${path#*/}"
    repo="${path%%/*}"; route="${path#*/}"
    gh -R "$owner/$repo" browse "$route"
  else log_err "Cannot open URL (install gh or xdg-open): $url"; return 1; fi
}

githr_open_file() {
  local root="$1" path="$2" editor_path editor_cmd
  [[ -n "$path" && "$path" != /* && "$path" != *$'\n'* && "$path" != .. && "$path" != ../* && "$path" != */../* && "$path" != */.. ]] || { log_err 'Invalid repository-relative file path.'; return 2; }
  editor_cmd="${VISUAL:-}"
  [[ -n "$editor_cmd" ]] || editor_cmd="${EDITOR:-}"
  if [[ -z "$editor_cmd" ]]; then
    if command -v sensible-editor >/dev/null 2>&1; then editor_cmd=sensible-editor
    elif command -v vi >/dev/null 2>&1; then editor_cmd=vi
    else log_err 'No editor configured; set VISUAL or EDITOR.'; return 1; fi
  fi
  editor_path="$root/$path"
  if [[ ! -e "$editor_path" && ! -L "$editor_path" ]] && ! git -C "$root" ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
    log_err "File is no longer available: $path"; return 1
  fi
  # Parse an editor command into argv without evaluating it. Paths remain one argument.
  local -a argv=()
  read -r -a argv <<<"$editor_cmd"
  [[ ${#argv[@]} -gt 0 ]] || { log_err 'Configured editor command is empty.'; return 1; }
  "${argv[@]}" "$editor_path"
}

githr_review_worktree() {
  local root="$1" path="$2" branch="$3" renderer="${GITHR_DIFF_RENDERER:-delta}"
  local -a cmd=()
  if command -v "$renderer" >/dev/null 2>&1; then
    case "$renderer" in delta) cmd=(delta --paging=always);; less) cmd=(less -R);; *) cmd=("$renderer");; esac
  elif command -v less >/dev/null 2>&1; then cmd=(less -R)
  else log_err 'Install delta or less to review comparisons.'; return 1; fi
  git -C "$path" -c color.ui=always diff --no-ext-diff --color=always "refs/heads/$branch" | "${cmd[@]}"
}
