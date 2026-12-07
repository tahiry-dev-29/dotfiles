#!/usr/bin/env bash
set -euo pipefail
id="${1:-}"
[[ "$id" =~ ^[0-9]+$ && -f "${GITHR_ROWS_FILE:-}" ]] || exit 0
if [[ -n "${GITHR_STATE_FILE:-}" && -f "$GITHR_STATE_FILE" ]]; then
  IFS=$'\t' read -r GITHR_CONTEXT GITHR_BRANCH_FILTER GITHR_ACTIVE_CATEGORY GITHR_SELECTED_BRANCH < "$GITHR_STATE_FILE"
fi
row="$(awk -F '\t' -v id="$id" '$1 == id {print; exit}' "$GITHR_ROWS_FILE")"
IFS=$'\t' read -r _ _ a b c d e f g h i j <<<"$row"

case "${GITHR_CONTEXT:-}" in
  COMMIT)
    printf 'COMMIT\n\n'
    git -C "$GITHR_REPO" show -s --format='%H%n%s%n%nAuthor   %an <%ae>%nDate     %ad%nParent   %p%nRefs     %D' --date=short "$a" 2>/dev/null
    printf '\nFILES / SUMMARY\n'
    git -C "$GITHR_REPO" show --stat --format= "$a" 2>/dev/null | head -18
    printf '\nACTIONS\nReview inline · side-by-side · create worktree · create branch · copy SHA · GitHub'
    ;;
  STATUS)
    if [[ "$b" == clean ]]; then printf 'WORKING TREE\n\n✓ Clean · no changes\n'; exit 0; fi
    local_status=modified
    case "$b" in
      '??') local_status=untracked;; *A*) local_status=added;; *D*) local_status=deleted;; *R*) local_status=renamed;; *M*) local_status=modified;;
    esac
    printf 'FILE\n\n%s\nStatus     %s (%s)\n' "$a" "$local_status" "$b"
    if git -C "$GITHR_REPO" ls-files --error-unmatch -- "$a" >/dev/null 2>&1; then
      printf '\nCHANGE SUMMARY\n'
      git -C "$GITHR_REPO" diff --stat HEAD -- "$a" 2>/dev/null || true
    else
      printf '\nCHANGE SUMMARY\n'
      line_count="$(wc -l < "$GITHR_REPO/$a" 2>/dev/null | tr -d ' ')"
      printf '+%s lines · untracked file\n' "${line_count:-0}"
    fi
    printf '\nREVIEW\nEnter inline diff · d side-by-side · o open file'
    ;;
  HISTORY)
    printf 'COMMIT\n\n'
    git -C "$GITHR_REPO" show -s --format='%H%n%s%n%nAuthor   %an <%ae>%nDate     %ad%nParent   %p%nRefs     %D' --date=short "$a" 2>/dev/null
    printf '\nCHANGES\n'
    git -C "$GITHR_REPO" diff-tree --no-commit-id --name-status -r --root "$a" 2>/dev/null | head -20
    printf '\nSUMMARY\n'
    git -C "$GITHR_REPO" show --stat --oneline --format= "$a" 2>/dev/null | head -12
    printf '\nACTIONS\nEnter inspect · a review · y copy SHA'
    ;;
  WORKTREES)
    printf 'WORKTREE\n\n%s\n\nHEAD       %s\nStatus     %s\nAhead/behind %s\nUpstream   %s\nEnv        %s\nDeps       %s\nPath       %s\n' \
      "$b" "$c" "$f" "$g" "${h:--}" "$([[ "$i" == 1 ]] && echo '✓ present' || echo '—')" \
      "$([[ "$j" == 1 ]] && echo '✓ present' || echo '—')" "$a"
    printf '\nACTIONS\nEnter to open contextual actions'
    ;;
  BRANCHES)
    if [[ "${GITHR_CATEGORY_SIDE:-0}" == 1 ]]; then
      for category in LOCAL MERGED UNMERGED 'DELETED HISTORY' REMOTE; do
        key="${category// /_}"
        if [[ "$key" == "${GITHR_ACTIVE_CATEGORY:-LOCAL}" ]]; then printf '> %s\n' "$category"; else printf '  %s\n' "$category"; fi
      done
      printf '\n↑↓ Move branches\n←→ / f Navigate categories\nEnter Open actions\n'
      exit 0
    fi
    printf 'BRANCH\n\n%s\n\nCurrent    %s\nMerged     %s\nUpstream   %s\nAhead/behind %s\nWorktree   %s\n\n%s\n' \
      "$a" "$([[ "$b" == 1 ]] && echo 'yes' || echo 'no')" "$([[ "$c" == 1 ]] && echo 'yes' || echo 'no')" \
      "${d:--}" "$e" "${f:--}" "$g"
    printf '\nACTIONS\nEnter to open contextual actions · f changes filter'
    ;;
esac
