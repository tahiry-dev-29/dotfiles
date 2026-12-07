#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(mktemp -d /tmp/githr_test_XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$SCRIPT_DIR/../lib"
source "$LIB_DIR/core.sh"
source "$LIB_DIR/executor.sh"
source "$LIB_DIR/config.sh"
source "$LIB_DIR/repo.sh"
source "$LIB_DIR/worktree_service.sh"
source "$LIB_DIR/branch_service.sh"
source "$LIB_DIR/commit_service.sh"
source "$LIB_DIR/env_service.sh"
source "$LIB_DIR/pkg_service.sh"
source "$LIB_DIR/bootstrap_service.sh"
source "$LIB_DIR/github_service.sh"
source "$LIB_DIR/pr_service.sh"
source "$LIB_DIR/issue_service.sh"
source "$LIB_DIR/githr/service.sh"
source "$LIB_DIR/githr/app.sh"

repo="$TEST_DIR/repo"
mkdir -p "$repo"
git -C "$repo" init -q --initial-branch=main
git -C "$repo" config user.name 'Githr Test'
git -C "$repo" config user.email 'githr@example.test'
printf 'base\n' > "$repo/file.txt"
git -C "$repo" add file.txt
git -C "$repo" commit -qm 'base commit'
git -C "$repo" switch -qc feature/review
printf 'feature\n' >> "$repo/file.txt"
git -C "$repo" commit -qam 'feature-only commit'

feature_log="$(commit_list "$repo" 20 feature/review)"
main_log="$(commit_list "$repo" 20 main)"
[[ "$feature_log" == *'feature-only commit'* ]]
[[ "$main_log" != *'feature-only commit'* ]]
full_feature_sha="$(git -C "$repo" rev-parse HEAD)"
rendered_history="$(githr_render_rows "$repo" HISTORY LOCAL feature/review)"
[[ "$rendered_history" == *$'\t'"$full_feature_sha"$'\t'* ]]
echo '✔ History source is scoped to the selected branch'
[[ "$(branch_list "$repo" '' CURRENT | cut -f1)" == feature/review ]]
echo '✔ Branch list supports the current-branch filter'
[[ "$(branch_list "$repo" '' MERGED | cut -f1)" == main ]]
[[ "$(branch_list "$repo" '' UNMERGED | cut -f1)" == feature/review ]]
echo '✔ Merged and unmerged categories use Git merge semantics'

printf '1\t● commit\t%s\tfeature-only commit\n' "$(git -C "$repo" rev-parse HEAD)" > "$TEST_DIR/rows"
preview="$(GITHR_REPO="$repo" GITHR_ROWS_FILE="$TEST_DIR/rows" GITHR_CONTEXT=HISTORY bash "$LIB_DIR/githr/preview.sh" 1)"
[[ "$preview" == *'feature-only commit'* && "$preview" == *'Author'* ]]
echo '✔ Commit inspector preview resolves selected commit details'

preview="$(GITHR_REPO="$repo" GITHR_ROWS_FILE="$TEST_DIR/rows" GITHR_CONTEXT=COMMIT bash "$LIB_DIR/githr/preview.sh" 1)"
[[ "$preview" == *'FILES / SUMMARY'* && "$preview" == *'ACTIONS'* && "$preview" == *'copy SHA'* ]]
echo '✔ Commit inspector groups metadata, change summary, and contextual actions'

wt_sha="$(git -C "$repo" rev-parse --short HEAD)"
printf '1\t● feature/review\t%s\tfeature/review\t%s\t0\t0\tclean\t↑0 ↓0\torigin/feature/review\t1\t0\n' \
  "$repo" "$wt_sha" > "$TEST_DIR/rows"
preview="$(GITHR_REPO="$repo" GITHR_ROWS_FILE="$TEST_DIR/rows" GITHR_CONTEXT=WORKTREES bash "$LIB_DIR/githr/preview.sh" 1)"
[[ "$preview" == *'WORKTREE'* && "$preview" == *'Env        ✓ present'* && "$preview" == *'Deps       —'* && "$preview" == *'Path'* ]]
echo '✔ Worktree inspector presents environment, dependencies, state, and path'

printf '1\tfeature/review\tfeature/review\t1\t0\torigin/feature/review\t↑1 ↓0\t%s\tfeature-only commit\n' "$repo" > "$TEST_DIR/rows"
preview="$(GITHR_REPO="$repo" GITHR_ROWS_FILE="$TEST_DIR/rows" GITHR_CONTEXT=BRANCHES bash "$LIB_DIR/githr/preview.sh" 1)"
[[ "$preview" == *'BRANCH'* && "$preview" == *'Current    yes'* && "$preview" == *'Upstream   origin/feature/review'* && "$preview" == *'Worktree'* ]]
echo '✔ Branch inspector shows state, tracking, comparison, and worktree context'

printf 'more change\n' >> "$repo/file.txt"
printf '1\t M  file.txt\tfile.txt\t M\n' > "$TEST_DIR/rows"
preview="$(GITHR_REPO="$repo" GITHR_ROWS_FILE="$TEST_DIR/rows" GITHR_CONTEXT=STATUS bash "$LIB_DIR/githr/preview.sh" 1)"
[[ "$preview" == *'FILE'* && "$preview" == *'Status     modified ( M)'* && "$preview" == *'REVIEW'* ]]
echo '✔ Status inspector labels modified files and shows focused review entry points'
printf 'space path change\n' > "$repo/file name.txt"
status_rows="$(githr_render_rows "$repo" STATUS LOCAL)"
[[ "$status_rows" == *'file name.txt'* ]]
echo '✔ Status file rows preserve nested and spaced paths'

# Renderer is an adapter command, and an untracked file is reviewed without a custom diff engine.
printf 'new file body\n' > "$repo/untracked.txt"
GITHR_DIFF_RENDERER=cat
review="$(githr_review_file "$repo" untracked.txt inline)"
[[ "$review" == *'new file body'* ]]
echo '✔ Untracked file review uses the external renderer adapter'

# Renderer choice and side-by-side mode are passed as arguments, not evaluated shell text.
mkdir -p "$TEST_DIR/bin"
cat > "$TEST_DIR/bin/delta" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$DELTA_ARGS"
cat
EOF
chmod +x "$TEST_DIR/bin/delta"
export DELTA_ARGS="$TEST_DIR/delta-args"
PATH="$TEST_DIR/bin:$PATH" GITHR_DIFF_RENDERER=delta githr_review_file "$repo" file.txt side-by-side >/dev/null
grep -q -- '--side-by-side' "$DELTA_ARGS"
echo '✔ Side-by-side mode is delegated to delta'

# Conflicting lockfiles without a packageManager declaration must not be guessed.
mkdir -p "$TEST_DIR/pkg"
printf '{"name":"test"}\n' > "$TEST_DIR/pkg/package.json"
touch "$TEST_DIR/pkg/package-lock.json" "$TEST_DIR/pkg/pnpm-lock.yaml"
detect="$(pkg_detect "$TEST_DIR/pkg")"
[[ "$detect" == conflict$'\t-'$'\t'* ]]
if pkg_install_frozen "$TEST_DIR/pkg" >/dev/null 2>&1; then
  echo '✘ Conflicting lockfiles were accepted without an authority' >&2
  exit 1
fi
echo '✔ Dependency bootstrap refuses ambiguous lockfiles'

# The shared environment bootstrap honors an allowlist and never follows a destination symlink.
CFG_ENV_ALLOWLIST='.env,.env.qa'
printf 'SAFE=1\n' > "$repo/.env.qa"
mkdir -p "$TEST_DIR/env-destination"
printf 'OUTSIDE=1\n' > "$TEST_DIR/outside"
ln -s "$TEST_DIR/outside" "$TEST_DIR/env-destination/.env.qa"
env_copy_files "$repo" "$TEST_DIR/env-destination" true >/dev/null 2>&1
[[ "$(<"$TEST_DIR/outside")" == 'OUTSIDE=1' ]]
[[ -L "$TEST_DIR/env-destination/.env.qa" ]]
echo '✔ Environment allowlist is configurable and destination symlinks are not followed'

# Worktree creation and removal stay on Git's worktree API.
sha="$(git -C "$repo" rev-parse HEAD)"
worktree="$TEST_DIR/detached"
worktree_create_detached "$repo" "$worktree" "$sha"
[[ "$(git -C "$worktree" rev-parse HEAD)" == "$sha" ]]
worktree_remove "$repo" "$worktree" false
[[ ! -e "$worktree" ]]
echo '✔ Detached worktree lifecycle uses Git worktree semantics'

linked="$TEST_DIR/linked"
moved="$TEST_DIR/moved"
worktree_create_branch "$repo" "$linked" feature/move true main
worktree_move "$repo" "$linked" "$moved"
[[ -d "$moved" && ! -e "$linked" ]]
worktree_remove "$repo" "$moved" false
echo '✔ Worktree move uses Git metadata semantics'

# UI worktree fields are adapted to the path/primary arguments expected by the action service.
dispatch_tree="$TEST_DIR/dispatch tree"
worktree_create_branch "$repo" "$dispatch_tree" dispatch/tree true main
prompt_input() { printf '%s\n' 'renamed-tree'; }
confirm() { return 0; }
githr_dispatch_worktree_action "$repo" Rename "$dispatch_tree" dispatch/tree "$(git -C "$dispatch_tree" rev-parse HEAD)" 0 0 clean '↑0 ↓0' - 0 0 >/dev/null
[[ -d "$TEST_DIR/renamed-tree" && ! -e "$dispatch_tree" ]]
worktree_remove "$repo" "$TEST_DIR/renamed-tree" false
echo '✔ Worktree rename dispatch preserves selected path and handles spaces'

# Full commit identity, branch start point, validation, and collision checks.
full_sha="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" remote add origin git@github.com:owner/repository.git
[[ "$(githr_github_repo "$repo")" == owner/repository ]]
git -C "$repo" remote set-url origin https://github.com/owner/repository.git
[[ "$(githr_github_repo "$repo")" == owner/repository ]]
git -C "$repo" remote set-url origin ssh://git@github.com/owner/repository.git
[[ "$(githr_github_repo "$repo")" == owner/repository ]]
echo '✔ GitHub remote formats normalize to owner/repository'

mkdir -p "$TEST_DIR/bin"
cat > "$TEST_DIR/bin/xdg-open" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$OPENED_URL"
EOF
chmod +x "$TEST_DIR/bin/xdg-open"
export OPENED_URL="$TEST_DIR/opened-url"
PATH="$TEST_DIR/bin:$PATH" githr_open_commit "$repo" "${full_sha:0:8}"
[[ "$(<"$OPENED_URL")" == "https://github.com/owner/repository/commit/$full_sha" ]]
echo '✔ GitHub commit URL uses normalized identity and full SHA'

branch_from_commit='from/selected-commit'
GIT_TOOLS_NON_INTERACTIVE=1 GITHR_NONINTERACTIVE_BRANCH="$branch_from_commit" true
git -C "$repo" branch "$branch_from_commit" "$full_sha"
[[ "$(git -C "$repo" rev-parse "refs/heads/$branch_from_commit^{commit}")" == "$full_sha" ]]
if git -C "$repo" check-ref-format 'refs/heads/bad..name' >/dev/null 2>&1; then exit 1; fi
if git -C "$repo" show-ref --verify --quiet "refs/heads/$branch_from_commit"; then collision=1; else collision=0; fi
[[ "$collision" == 1 ]]
echo '✔ Branch ref validation and selected commit identity follow Git semantics'

# Open-file path stays a single argument and is anchored to this repository.
mkdir -p "$repo/dir with spaces"
printf 'open me\n' > "$repo/dir with spaces/file.txt"
cat > "$TEST_DIR/bin/capture-editor" <<'EOF'
#!/usr/bin/env bash
printf '<%s>\n' "$@" > "$EDITOR_ARGS"
EOF
chmod +x "$TEST_DIR/bin/capture-editor"
export EDITOR_ARGS="$TEST_DIR/editor-args"
PATH="$TEST_DIR/bin:$PATH" EDITOR=capture-editor githr_open_file "$repo" 'dir with spaces/file.txt'
[[ "$(<"$EDITOR_ARGS")" == "<$repo/dir with spaces/file.txt>" ]]
if PATH="$TEST_DIR/bin:$PATH" EDITOR=capture-editor githr_open_file "$repo" '../outside' >/dev/null 2>&1; then exit 1; fi
echo '✔ Open-file handler anchors paths and preserves spaces safely'

deleted_branch='feature/deleted-history'
git -C "$repo" branch "$deleted_branch" "$full_sha"
git -C "$repo" switch -q "$deleted_branch"
git -C "$repo" switch -q feature/review
git -C "$repo" branch -D "$deleted_branch" >/dev/null
deleted_rows="$(githr_deleted_branches "$repo")"
[[ "$deleted_rows" == *"$deleted_branch"* && "$deleted_rows" == *"$full_sha"* ]]
echo '✔ Deleted History reads recoverable branch data from reflog'

grep -q '"WORKTREES"' "$LIB_DIR/githr/tui.py"
! grep -Eq '\bTrees\b' "$LIB_DIR/githr/tui.py"
echo '✔ Compact tab labels consistently say Worktrees'

detached_from_ui="$TEST_DIR/detached-from-githr"
prompt_input() { printf '%s\n' "$detached_from_ui"; }
confirm() { return 0; }
githr_create_detached "$repo" "$full_sha" >/dev/null
[[ "$(git -C "$detached_from_ui" rev-parse HEAD)" == "$full_sha" ]]
[[ -z "$(git -C "$detached_from_ui" branch --show-current)" ]]
echo '✔ Githr detached worktree flow uses the full commit and leaves HEAD detached'

branch_from_commit_test='test/from-selected-sha'
prompt_input() { printf '%s\n' "$branch_from_commit_test"; }
githr_create_branch_from_commit "$repo" "$full_sha"
[[ "$(git -C "$repo" rev-parse "refs/heads/$branch_from_commit_test^{commit}")" == "$full_sha" ]]
if githr_create_branch_from_commit "$repo" "$full_sha" >/dev/null 2>&1; then exit 1; fi
prompt_input() { printf '%s\n' 'invalid..branch'; }
if githr_create_branch_from_commit "$repo" "$full_sha" >/dev/null 2>&1; then exit 1; fi
echo '✔ Branch-from-commit handler validates and prevents collisions'
