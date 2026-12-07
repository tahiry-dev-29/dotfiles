#!/usr/bin/env bash
# Githr read/review/worktree workbench. Keeps Git mutations in domain services.
set -euo pipefail

githr_render_rows() {
  local root="$1" context="$2" branch_filter="$3" selected_branch="${4:-}"
  local raw n=0
  local -a rows=()
  case "$context" in
    STATUS)
      while IFS= read -r -d '' raw; do
        [[ -n "$raw" ]] || continue
        local code="${raw:0:2}" path="${raw:3}"
        if [[ "$code" == *R* || "$code" == *C* ]]; then IFS= read -r -d '' raw || true; fi
        rows+=("$((++n))"$'\t'"$code  $path"$'\t'"$path"$'\t'"$code")
      done < <(git -C "$root" status --porcelain=v1 -z --untracked-files=all)
      ;;
    HISTORY)
      local hist_branch="${selected_branch:-$(git -C "$root" branch --show-current 2>/dev/null)}"
      [[ -n "$hist_branch" ]] || hist_branch=HEAD
      local hist_tip
      hist_tip="$(git -C "$root" rev-parse --short "$hist_branch" 2>/dev/null || true)"
      while IFS=$'\t' read -r sha author date subject; do
        [[ -n "$sha" ]] || continue
        local marker=' '; [[ "$sha" == "$hist_tip" ]] && marker='●'
        local full_sha
        full_sha="$(git -C "$root" rev-parse --verify --quiet --end-of-options "$sha^{commit}")" || continue
        rows+=("$((++n))"$'\t'"$marker $sha  $subject  ·  $author  ·  $date"$'\t'"$full_sha"$'\t'"$subject")
      done < <(commit_list "$root" 500 "$hist_branch")
      ;;
    WORKTREES)
      while IFS=$'\t' read -r path branch sha main detached state counts upstream; do
        [[ -n "$path" ]] || continue
        local marker='○'; [[ "$main" == 1 ]] && marker='●'
        local bootstrap_state="" env_found=0 deps_found=0 env_file
        while IFS= read -r env_file; do
          if [[ -f "$path/$env_file" && ! -L "$path/$env_file" ]]; then bootstrap_state+=' · env ✓'; env_found=1; break; fi
        done < <(_env_names allow)
        if [[ -d "$path/node_modules" || -f "$path/.pnp.cjs" || -f "$path/.yarn/install-state.gz" ]]; then bootstrap_state+=' · deps ✓'; deps_found=1; fi
        [[ "$detached" == 1 ]] && branch="detached: $sha"
        rows+=("$((++n))"$'\t'"$marker $branch  ·  $state$bootstrap_state  ·  $counts  ·  $path"$'\t'"$path"$'\t'"$branch"$'\t'"$sha"$'\t'"$main"$'\t'"$detached"$'\t'"$state"$'\t'"$counts"$'\t'"$upstream"$'\t'"$env_found"$'\t'"$deps_found")
      done < <(worktree_list "$root")
      ;;
    BRANCHES)
      if [[ "$branch_filter" == DELETED ]]; then
        while IFS=$'\t' read -r branch sha date; do
          [[ -n "$branch" ]] || continue
          rows+=("$((++n))"$'\t'"  $branch  ·  deleted  ·  $sha  ·  $date"$'\t'"$branch"$'\t'"0"$'\t'"0"$'\t'"-"$'\t'"$date"$'\t'"-"$'\t'"$sha")
        done < <(githr_deleted_branches "$root")
      elif [[ "$branch_filter" == REMOTE ]]; then
        while IFS=$'\t' read -r branch date subject; do
          [[ -n "$branch" ]] || continue
          rows+=("$((++n))"$'\t'"  $branch  ·  remote  ·  $date  ·  $subject"$'\t'"$branch"$'\t'"0"$'\t'"0"$'\t'"-"$'\t'"$date"$'\t'"-"$'\t'"$subject")
        done < <(remote_branch_list "$root")
      else
        while IFS=$'\t' read -r branch is_current merged upstream counts path subject; do
          [[ -n "$branch" ]] || continue
          local marker=' ' merge_label=unmerged
          [[ "$is_current" == 1 ]] && marker='●'; [[ "$merged" == 1 ]] && merge_label=merged
          rows+=("$((++n))"$'\t'"$marker $branch  ·  $merge_label  ·  ${upstream:--}  ·  $counts  ·  ${path:--}  ·  $subject"$'\t'"$branch"$'\t'"$is_current"$'\t'"$merged"$'\t'"${upstream:--}"$'\t'"$counts"$'\t'"${path:--}"$'\t'"$subject")
        done < <(branch_list "$root" "" "$branch_filter")
      fi
      ;;
  esac
  if (( n == 0 )); then
    case "$context" in
      STATUS) rows+=("1"$'\t'"✓  Working tree clean"$'\t'""$'\t'"clean");;
      HISTORY) rows+=("1"$'\t'"No commits for this ref"$'\t'""$'\t'"");;
      WORKTREES) rows+=("1"$'\t'"No worktrees found"$'\t'""$'\t'"");;
      BRANCHES) rows+=("1"$'\t'"No branches match $branch_filter"$'\t'""$'\t'"");;
    esac
  fi
  printf '%s\n' "${rows[@]}"
}

githr_run() {
  local root="$1" context="${2:-STATUS}" selected_branch="${3:-}"
  python3 "$LIB_DIR/githr/tui.py" "$root" "$GITHR_BIN" "$GITHR_PREVIEW_SCRIPT" "$context" "$selected_branch"
}

githr_render_sources() {
  local root="$1" kind="$2" number title author branch base checks state tag sha remote date subject
  case "$kind" in
    PRS)
      github_is_available "$root" || { log_err 'GitHub CLI authentication or GitHub remote is unavailable.'; return 1; }
      while IFS=$'\t' read -r number title author branch base checks state; do
        [[ -n "$number" ]] || continue
        printf 'PR #%s  %s  ·  %s → %s  ·  %s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$number" "$title" "$branch" "$base" "$checks" "$number" "$title" "$author" "$branch" "$base" "$checks" "$state"
      done < <(githr_list_prs "$root") ;;
    ISSUES)
      github_is_available "$root" || { log_err 'GitHub CLI authentication or GitHub remote is unavailable.'; return 1; }
      while IFS=$'\t' read -r number title author state; do
        [[ -n "$number" ]] || continue
        printf 'Issue #%s  %s  ·  %s  ·  %s\t%s\t%s\t%s\t%s\n' "$number" "$title" "$author" "$state" "$number" "$title" "$author" "$state"
      done < <(github_list_issues "$root") ;;
    TAGS)
      while IFS=$'\t' read -r tag date subject; do
        [[ -n "$tag" ]] || continue
        sha="$(git -C "$root" rev-parse --verify --quiet --end-of-options "refs/tags/$tag^{commit}")" || continue
        printf '%s  ·  %s  ·  %s\t%s\t%s\n' "$tag" "$date" "$subject" "$tag" "$sha"
      done < <(tag_list "$root") ;;
    REMOTES)
      while IFS=$'\t' read -r remote date subject; do
        [[ -n "$remote" ]] || continue
        printf '%s  ·  %s  ·  %s\t%s\t%s\t%s\n' "$remote" "$date" "$subject" "$remote" "$date" "$subject"
      done < <(remote_branch_list "$root") ;;
    *) log_err "Unknown repository source: $kind"; return 2 ;;
  esac
}

githr_deleted_branches() {
  local root="$1" sha subject name
  while IFS=$'\t' read -r sha subject; do
    [[ "$subject" == *'checkout: moving from '*" to "* ]] || continue
    name="${subject##* to }"
    [[ "$name" != HEAD && "$name" != "$(git -C "$root" branch --show-current 2>/dev/null)" ]] || continue
    git -C "$root" show-ref --verify --quiet "refs/heads/$name" && continue
    printf '%s\t%s\t%s\n' "$name" "$sha" "$(git -C "$root" show -s --format=%cs "$sha" 2>/dev/null)"
  done < <(git -C "$root" reflog --format='%H%x09%gs' 2>/dev/null | awk -F '\t' '!seen[$2]++')
}

githr_pr_actions() {
  local root="$1" number="$2" title="$3" branch="$4" state="$5" checks="$6" choice="${7:-}" dest
  [[ -n "$choice" ]] || choice="$(printf 'Inspect\nOpen GitHub\nCreate worktree\n' | fzf --reverse --height=40% --prompt="PR #$number  / ")" || return 0
  case "$choice" in
    Inspect) github_view_pr "$root" "$number" | less -R ;;
    'Open GitHub') pr_open_web "$root" "$number" ;;
    'Create worktree')
      dest="$(format_worktree_path "$root" "pr-$number")"; dest="$(prompt_input 'Worktree path' "$dest")"
      printf 'Create detached worktree from PR #%s\n  %s\n  %s\n' "$number" "$title" "$dest"
      confirm 'Proceed and bootstrap?' && pr_create_worktree "$root" "$number" "$dest" detached && bootstrap_worktree "$root" "$dest" "PR #$number" ;;
  esac
}

githr_issue_actions() {
  local root="$1" number="$2" title="$3" state="$4" choice="${5:-}" branch dest base
  [[ -n "$choice" ]] || choice="$(printf 'Inspect\nOpen GitHub\nCreate worktree\n' | fzf --reverse --height=40% --prompt="Issue #$number  / ")" || return 0
  case "$choice" in
    Inspect) github_view_issue "$root" "$number" | less -R ;;
    'Open GitHub') gh -R "$(git -C "$root" remote get-url origin)" issue view "$number" --web ;;
    'Create worktree')
      branch="$(prompt_input 'Branch name' "$(issue_suggest_branch "$number" "$title")")"
      git -C "$root" check-ref-format "refs/heads/$branch" >/dev/null 2>&1 || { log_err 'Invalid branch name.'; return 1; }
      base="$(get_default_base_branch "$root")"; dest="$(format_worktree_path "$root" "$branch")"; dest="$(prompt_input 'Worktree path' "$dest")"
      printf 'Create branch/worktree for issue #%s\n  Branch: %s from %s\n  Path: %s\n' "$number" "$branch" "$base" "$dest"
      confirm 'Proceed and bootstrap?' && worktree_create_branch "$root" "$dest" "$branch" true "$base" && bootstrap_worktree "$root" "$dest" "Issue #$number" ;;
  esac
}

githr_tag_actions() {
  local root="$1" tag="$2" sha="$3" choice="${4:-}" dest
  [[ -n "$choice" ]] || choice="$(printf 'Inspect\nOpen GitHub\nCreate detached worktree\n' | fzf --reverse --height=40% --prompt="tag  / ")" || return 0
  case "$choice" in
    Inspect) git -C "$root" show -s --decorate --format=fuller "$tag" | less -R ;;
    'Open GitHub') gh -R "$(git -C "$root" remote get-url origin)" browse "releases/tag/$tag" ;;
    'Create detached worktree') githr_create_detached "$root" "$sha" ;;
  esac
}

githr_review_refs() {
  local root="$1" base="$2" head="$3" renderer="${GITHR_DIFF_RENDERER:-delta}" mode="${4:-}"
  [[ -n "$mode" ]] || mode="$(printf 'Inline\nSide-by-side\n' | fzf --reverse --height=30% --prompt='review mode  / ')" || return 0
  local -a cmd=()
  if command -v "$renderer" >/dev/null 2>&1; then
    case "$renderer" in
      delta) cmd=(delta "--paging=${GITHR_DIFF_PAGING:-always}"); [[ "$mode" == 'Side-by-side' ]] && cmd+=(--side-by-side) ;;
      less) cmd=(less -R); [[ "$mode" == 'Side-by-side' ]] && { log_err 'Side-by-side review requires delta.'; return 1; } ;;
      *) cmd=("$renderer") ;;
    esac
  elif command -v less >/dev/null 2>&1; then renderer=less; cmd=(less -R)
  else log_err 'Install delta or less to review comparisons.'; return 1; fi
  git -C "$root" -c color.ui=always diff --no-ext-diff --color=always "refs/heads/$base...refs/heads/$head" | "${cmd[@]}"
}

githr_create_detached() {
  local root="$1" ref="$2" sha dest
  commit_verify "$root" "$ref" || { log_err "Invalid commit reference."; return 1; }
  sha="$(git -C "$root" rev-parse --verify --end-of-options "$ref^{commit}")"
  dest="$(format_worktree_path "$root" "review-$sha")"
  dest="$(prompt_input "Worktree path" "$dest")"
  [[ -n "$dest" ]] || return 1
  printf 'Create detached worktree\n  Ref: %s\n  Path: %s\n  Then copy allowed env files and install dependencies deterministically.\n' "$sha" "$dest"
  confirm "Create this worktree?" || return 0
  worktree_create_detached "$root" "$dest" "$sha" && bootstrap_worktree "$root" "$dest" "$sha"
}

githr_create_branch_from_commit() {
  local root="$1" sha="$2" branch
  branch="$(prompt_input 'New branch name')"
  sha="$(git -C "$root" rev-parse --verify --end-of-options "$sha^{commit}")" || { log_err 'Invalid commit.'; return 1; }
  printf 'Create branch from commit\n  Branch: %s\n  Start point: %s\n' "$branch" "$sha"
  confirm 'Proceed?' || return 0
  branch_create_at "$root" "$branch" "$sha"
}

githr_dispatch_worktree_action() {
  local root="$1" action="$2" path="$3" branch="$4" sha="$5" primary="$6" detached="$7" state="$8" counts="$9" upstream="${10}" env_found="${11}"
  githr_actions "$root" WORKTREES "$path" "$branch" "$sha" "$primary" "$detached" "$state" "$counts" "$upstream" "$env_found" "$action"
}

githr_actions() {
  local root="$1" context="$2" a="$3" b="$4" c="$5" d="$6" e="$7" f="$8" g="$9" h="${10}" i="${11}" choice="${12:-}"
  [[ -z "$a" ]] && return 0
  local -a choices=()
  case "$context" in
    STATUS) choices=('Review side-by-side') ;;
    WORKTREES) choices=('Open' 'Open shell' 'Compare' 'Move' 'Rename' 'Remove') ;;
    BRANCHES)
      if [[ "${branch_filter:-LOCAL}" == DELETED ]]; then choices=('Inspect history' 'Restore branch' 'Create detached worktree' 'Open GitHub')
      elif [[ "${branch_filter:-LOCAL}" == REMOTE ]]; then choices=('Inspect history' 'Checkout local branch' 'Create worktree')
      else choices=('Inspect history' 'Open GitHub' 'Switch' 'Create worktree' 'Rename' 'Delete'); fi ;;
  esac
  if [[ -z "$choice" ]]; then
    choice="$(printf '%s\n' "${choices[@]}" | fzf --reverse --height=40% --prompt='action  / ' --header="$context · selected object")" || return 0
  fi
  case "$context:$choice" in
    STATUS:Review\ side-by-side) githr_review_file "$root" "$a" side-by-side ;;
    WORKTREES:Open) githr_open_url "file://$a" ;;
    WORKTREES:Open\ shell) (cd "$a" && exec "${SHELL:-/bin/bash}" -i);;
    WORKTREES:Compare)
      local compare_branch
      compare_branch="$(git -C "$root" for-each-ref --format='%(refname:short)' refs/heads/ | fzf --reverse --height=50% --prompt='compare worktree against  / ')" || return 0
      [[ -n "$compare_branch" ]] && githr_review_worktree "$root" "$a" "$compare_branch" ;;
    WORKTREES:Move)
      local destination
      [[ "$d" == 1 ]] && { log_err 'The primary worktree cannot be moved from githr.'; return 1; }
      destination="$(prompt_input 'New worktree path' "$(dirname "$a")/$(basename "$a")-moved")"
      printf 'Move worktree\n  From: %s\n  To: %s\n' "$a" "$destination"
      confirm 'Proceed?' && worktree_move "$root" "$a" "$destination" ;;
    WORKTREES:Rename)
      local new_name new_path parent
      [[ "$d" == 1 ]] && { log_err 'The primary worktree cannot be renamed from githr.'; return 1; }
      new_name="$(prompt_input 'Worktree name' "$(basename "$a")")"
      [[ "$new_name" =~ ^[A-Za-z0-9._-]+$ ]] || { log_err 'Invalid worktree name.'; return 1; }
      parent="$(dirname "$a")"
      new_path="$parent/$new_name"
      printf 'Rename worktree\n  From: %s\n  To: %s\n' "$a" "$new_path"
      if confirm 'Proceed?'; then
        if worktree_move "$root" "$a" "$new_path"; then
          printf 'Worktree renamed: %s\n' "$new_path"
        else
          log_err "Could not rename worktree to: $new_path"
          return 1
        fi
      fi ;;
    WORKTREES:Remove)
      local force=false dirty_status=0
      worktree_dirty_check "$a" || dirty_status=$?
      (( dirty_status == 1 )) && force=true
      [[ "$d" == 1 ]] && { log_err 'The primary worktree cannot be removed from githr.'; return 1; }
      printf 'Remove worktree via git worktree\n  Path: %s\n  State: %s\n' "$a" "$f"
      [[ "$force" == true ]] && printf '  Warning: uncommitted changes will be discarded.\n'
      confirm 'Remove this worktree?' && worktree_remove "$root" "$a" "$force" ;;
    BRANCHES:Inspect\ history)
      if [[ "${branch_filter:-LOCAL}" == DELETED ]]; then GITHR_OPEN_HISTORY_BRANCH="$g"
      else GITHR_OPEN_HISTORY_BRANCH="$a"; fi ;;
    BRANCHES:Restore\ branch)
      local restore_name
      restore_name="$(prompt_input 'Restore branch name' "$a")"
      git -C "$root" check-ref-format "refs/heads/$restore_name" >/dev/null 2>&1 || { log_err 'Invalid branch name.'; return 1; }
      git -C "$root" show-ref --verify --quiet "refs/heads/$restore_name" && { log_err "Branch already exists: $restore_name"; return 1; }
      printf 'Restore historical branch\n  Name: %s\n  Commit: %s\n' "$restore_name" "$g"
      confirm 'Proceed?' && branch_create_at "$root" "$restore_name" "$g" ;;
    BRANCHES:Create\ detached\ worktree) githr_create_detached "$root" "$g" ;;
    BRANCHES:Open\ GitHub)
      if [[ "${branch_filter:-LOCAL}" == DELETED ]]; then githr_open_commit "$root" "$g"
      else githr_open_branch "$root" "$a"; fi ;;
    BRANCHES:Checkout\ local\ branch)
      printf 'Checkout remote branch locally\n  Ref: %s\n' "$a"
      confirm 'Proceed?' && remote_track_and_switch "$root" "$a" ;;
    BRANCHES:Switch)
      printf 'Switch worktree to branch\n  Branch: %s\n' "$a"
      confirm 'Proceed?' && branch_switch "$root" "$a" ;;
    BRANCHES:Create\ worktree)
      local dest work_branch="$a" create_new=false base_ref=""
      if [[ "${branch_filter:-ALL}" == REMOTE ]]; then work_branch="${a#*/}"; create_new=true; base_ref="$a"; fi
      dest="$(format_worktree_path "$root" "$work_branch")"
      printf 'Create worktree for %s\n  Path: %s\n' "$a" "$dest"
      confirm 'Proceed?' && worktree_create_branch "$root" "$dest" "$work_branch" "$create_new" "$base_ref" && bootstrap_worktree "$root" "$dest" "$work_branch" ;;
    BRANCHES:Rename)
      local new; new="$(prompt_input 'New branch name')"
      git -C "$root" check-ref-format "refs/heads/$new" >/dev/null 2>&1 || { log_err 'Invalid branch name.'; return 1; }
      printf 'Rename %s → %s\n' "$a" "$new"; confirm 'Proceed?' && branch_rename "$root" "$a" "$new" ;;
    BRANCHES:Delete)
      is_protected_branch "$root" "$a" && { log_err 'Protected branch.'; return 1; }
      [[ "$b" == 1 ]] && { log_err 'Current branch cannot be deleted here.'; return 1; }
      [[ "$f" != '-' ]] && { log_err "Branch is checked out at $f"; return 1; }
      printf 'Delete branch %s (%s)\n' "$a" "$([[ "$c" == 1 ]] && echo merged || echo unmerged)"
      if [[ "$c" == 1 ]]; then confirm 'Delete merged branch?' && branch_delete "$root" "$a" false
      else confirm 'Delete unmerged branch permanently?' && branch_delete "$root" "$a" true; fi ;;
  esac
}
