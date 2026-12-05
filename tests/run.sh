#!/usr/bin/env bash
#
# gitpush test suite — no dependency beyond bash + git.
# Each end-to-end case drives the real script against a throwaway clone of a
# local bare remote, feeding menu answers on stdin, then asserts on Git state.
#
#   tests/run.sh                      # run everything
#   BASH_BIN=/bin/bash tests/run.sh   # run the script under another bash (e.g. 3.2 on macOS)
#   tests/run.sh merge                # only tests whose name contains "merge"

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GITPUSH="$ROOT/git-push.sh"
BASH_BIN=${BASH_BIN:-bash}
FILTER=${1:-}
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

# Hermetic Git: no user/system config, fixed identity, deterministic language.
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$TMP_ROOT/gitconfig"
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com
export GITPUSH_LANG=en GITPUSH_NO_LOGS=1 NO_COLOR=1
unset GITPUSH_MAIN GITPUSH_REMOTE GITPUSH_CONVENTIONAL GITPUSH_LOG_FILE LC_ALL
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main

OUT=""
STATUS=0

# ---------- helpers ----------

fail() {
  printf '    ✖ %s\n' "$1"
  if [[ -n $OUT ]]; then printf '%s\n' "$OUT" | tail -n 30 | sed 's/^/      │ /'; fi
  exit 1
}
assert_eq() { [[ $1 == "$2" ]] || fail "${3:-value}: expected [$2], got [$1]"; }
assert_contains() { [[ $OUT == *"$1"* ]] || fail "output does not contain [$1]"; }
assert_not_contains() { [[ $OUT != *"$1"* ]] || fail "output should not contain [$1]"; }
assert_cmd() { "$@" >/dev/null 2>&1 || fail "expected success: $*"; }
assert_not_cmd() { if "$@" >/dev/null 2>&1; then fail "expected failure: $*"; fi; }

with_timeout() {
  if command -v timeout >/dev/null 2>&1; then timeout 20 "$@"; else "$@"; fi
}

# gitpush <answers> [args...] — answers are printf %b-expanded, one per line.
gitpush() {
  local input=$1
  shift
  OUT=$(printf '%b' "$input" | with_timeout "$BASH_BIN" "$GITPUSH" "$@" 2>&1)
  STATUS=$?
}

# Fresh clone of a bare remote with one pushed commit on main; cds into it.
new_repo() {
  local dir
  dir=$(mktemp -d "$TMP_ROOT/case.XXXXXX")
  git init -q --bare "$dir/remote.git"
  git -C "$dir/remote.git" symbolic-ref HEAD refs/heads/main
  git clone -q "$dir/remote.git" "$dir/work" 2>/dev/null
  cd "$dir/work" || exit 1
  echo "# demo" >README.md
  git add README.md
  git commit -qm "chore: init"
  git push -q -u origin main
}

# Makes the current clone look like a GitHub checkout with an open PR, offline:
# the remote moves under a "github.com" directory (gitpush only checks the URL)
# and a fake `gh` answers `gh pr view` with a PR URL. Call right after new_repo.
use_fake_github() {
  local dir bin
  dir=$(dirname "$PWD")
  mkdir -p "$dir/github.com" "$dir/bin"
  mv "$dir/remote.git" "$dir/github.com/remote.git"
  git remote set-url origin "$dir/github.com/remote.git"
  bin="$dir/bin"
  cat >"$bin/gh" <<'EOF'
#!/usr/bin/env bash
if [[ $1 == pr && $2 == view ]]; then echo "https://github.com/demo/webapp/pull/1"; exit 0; fi
echo "fake gh: unexpected call: $*" >&2
exit 1
EOF
  chmod +x "$bin/gh"
  PATH="$bin:$PATH"
}

commit_file() { # $1 = file, $2 = message
  echo "$2" >"$1"
  git add "$1"
  git commit -qm "$2"
}

branch() { git symbolic-ref --short HEAD; }
subject() { git log -1 --format=%s "${1:-HEAD}"; }
parent_count() { git rev-list --parents -n 1 "$1" | wc -w | tr -d ' '; }
remote_has_branch() { [[ -n $(git ls-remote --heads origin "$1") ]]; }

# ---------- CLI ----------

test_version_flag() {
  gitpush "" --version
  assert_eq "$STATUS" 0 "exit code"
  assert_contains "gitpush 3."
}

test_help_in_french() {
  gitpush "" --help --lang fr
  assert_eq "$STATUS" 0 "exit code"
  assert_contains "Utilisation"
}

# Regression: v3.0.0 crashed with "BASH_SOURCE[0]: unbound variable" when
# run as `curl … | bash -s -- <args>` (no source file, so BASH_SOURCE is empty).
test_runs_when_piped_into_bash() {
  OUT=$(with_timeout "$BASH_BIN" -s -- --version <"$GITPUSH" 2>&1)
  STATUS=$?
  assert_eq "$STATUS" 0 "exit code"
  assert_contains "gitpush 3."
}

test_unknown_option_exits_2() {
  gitpush "" --bogus
  assert_eq "$STATUS" 2 "exit code"
  assert_contains "--bogus"
}

test_outside_a_repository() {
  cd "$(mktemp -d "$TMP_ROOT/norepo.XXXXXX")" || exit 1
  gitpush ""
  assert_eq "$STATUS" 1 "exit code"
  assert_contains "Not a Git repository"
}

test_closed_stdin_exits_instead_of_looping() {
  new_repo
  gitpush ""
  [[ $STATUS -ne 0 && $STATUS -ne 124 ]] || fail "expected a clean failure, got status $STATUS"
}

# ---------- branch creation ----------

test_new_branch_from_main_pushes_conventional_commit() {
  new_repo
  local main_before
  main_before=$(git rev-parse origin/main)
  echo "login" >login.txt
  # new branch from main · feature · name · commit all · message · don't merge
  gitpush "1\n1\nUser Auth\n1\nadd login\n3\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_eq "$(branch)" "feature/user-auth" "branch"
  assert_eq "$(subject)" "feat: add login" "commit subject"
  assert_cmd remote_has_branch feature/user-auth
  assert_eq "$(git rev-parse origin/main)" "$main_before" "origin/main untouched"
}

# Regression: v2 never created the branch when the base differed from the
# current branch, then pushed a branch that did not exist.
test_new_branch_from_main_while_on_develop_is_based_on_main() {
  new_repo
  git switch -qc develop
  commit_file dev.txt "develop only"
  git push -q -u origin develop
  local develop_commit
  develop_commit=$(git rev-parse HEAD)
  echo "fix" >fix.txt
  # on develop: 1 continue · 2 new from main · 3 quit
  gitpush "2\n2\nnull pointer\n1\nguard null\n3\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_eq "$(branch)" "fix/null-pointer" "branch"
  assert_not_cmd git merge-base --is-ancestor "$develop_commit" HEAD
  assert_eq "$(subject)" "fix: guard null" "commit subject"
  assert_cmd remote_has_branch fix/null-pointer
}

test_new_branch_from_develop() {
  new_repo
  git switch -qc develop
  commit_file dev.txt "develop only"
  git push -q -u origin develop
  local develop_commit
  develop_commit=$(git rev-parse HEAD)
  git switch -q main
  # on main with develop: 1 from main · 2 from develop · 3 quit
  gitpush "2\n1\nsearch\n3\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_eq "$(branch)" "feature/search" "branch"
  assert_cmd git merge-base --is-ancestor "$develop_commit" HEAD
  assert_cmd remote_has_branch feature/search
}

test_setup_develop_then_branch_from_it() {
  new_repo
  # on main without develop: 1 from main · 2 set up develop · 3 quit
  gitpush "2\n1\nfirst\n3\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_cmd remote_has_branch develop
  assert_eq "$(branch)" "feature/first" "branch"
}

test_existing_branch_name_is_rejected() {
  new_repo
  git branch feature/dup
  echo "x" >x.txt
  gitpush "1\n1\ndup\nother\n1\nwork\n3\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_contains "already exists"
  assert_eq "$(branch)" "feature/other" "branch"
}

# ---------- commits ----------

test_commit_message_is_never_evaluated() {
  new_repo
  git switch -qc feature/inj
  echo "x" >x.txt
  # shellcheck disable=SC2016 # the literal $(...) is the hostile input under test
  local msg='$(touch PWNED) "; touch PWNED2; "'
  gitpush "1\n1\n${msg}\n3\n"
  assert_eq "$STATUS" 0 "exit code"
  [[ ! -e PWNED && ! -e PWNED2 ]] || fail "commit message was executed"
  assert_eq "$(subject)" "feat: ${msg}" "commit subject"
}

test_existing_conventional_message_is_kept() {
  new_repo
  git switch -qc feature/conv
  echo "x" >x.txt
  gitpush "1\n1\nfix(api): handle null\n3\n"
  assert_eq "$(subject)" "fix(api): handle null" "commit subject"
}

test_message_flag_skips_the_prompt() {
  new_repo
  git switch -qc feature/flag
  echo "x" >x.txt
  gitpush "1\n1\n3\n" -m "quick change"
  assert_eq "$STATUS" 0 "exit code"
  assert_eq "$(subject)" "feat: quick change" "commit subject"
}

test_stash_keeps_changes_out_of_the_commit() {
  new_repo
  git switch -qc feature/stash
  echo "wip" >wip.txt
  # continue · stash (1 commit all · 2 stash · 3 quit) · don't merge
  gitpush "1\n2\n3\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_eq "$(git stash list | wc -l | tr -d ' ')" 1 "stash entries"
  assert_eq "$(git status --porcelain)" "" "worktree"
}

# ---------- merge, tag, cleanup ----------

test_merge_commit_then_delete_branch() {
  new_repo
  git switch -qc feature/login
  echo "a" >a.txt
  # continue · commit all · message · merge commit · no tag · delete
  gitpush "1\n1\nadd a\n1\nn\ny\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_eq "$(branch)" "main" "branch"
  assert_eq "$(parent_count origin/main)" 3 "merge commit (sha + 2 parents)"
  assert_cmd git cat-file -e origin/main:a.txt
  assert_not_cmd git show-ref --verify refs/heads/feature/login
  assert_not_cmd remote_has_branch feature/login
}

test_squash_merge_creates_a_single_commit() {
  new_repo
  git switch -qc feature/sq
  commit_file one.txt "one"
  commit_file two.txt "two"
  # continue · (clean tree) · squash · message · no tag · delete
  gitpush "1\n2\nfeat: squashed work\nn\ny\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_eq "$(subject origin/main)" "feat: squashed work" "squash subject"
  assert_eq "$(parent_count origin/main)" 2 "single-parent commit"
  assert_eq "$(git rev-list --count origin/main)" 2 "commits on main"
  assert_not_cmd git show-ref --verify refs/heads/feature/sq
}

# Regression: before a merge, gitpush said "merging locally will mark the pull
# request as merged". GitHub does that for a merge commit, but a squash creates
# a new commit it cannot link to the PR, so the PR stays open.
test_pr_hint_does_not_claim_a_squash_merges_the_pr() {
  new_repo
  use_fake_github
  git switch -qc feature/pr
  commit_file pr.txt "add pr"
  git push -q -u origin feature/pr
  # continue · (clean tree, PR already open) · squash · message · no tag · keep
  gitpush "1\n2\nfeat: squashed\nn\nn\n"
  assert_eq "$STATUS" 0 "exit code"
  assert_contains "Pull request already open: https://github.com/demo/webapp/pull/1"
  assert_not_contains "will mark the pull request as merged"
  assert_contains "a squash leaves it open"
}

test_release_tag_suggests_next_semver() {
  new_repo
  git tag -a v1.2.3 -m "v1.2.3"
  git push -q origin v1.2.3
  git switch -qc feature/tag
  echo "t" >t.txt
  # continue · commit all · message · merge · tag yes · 2 = minor · delete
  gitpush "1\n1\nadd t\n1\ny\n2\ny\n"
  assert_eq "$STATUS" 0 "exit code"
  [[ -n $(git ls-remote --tags origin v1.3.0) ]] || fail "v1.3.0 not pushed"
}

test_merge_conflict_abort_restores_state() {
  new_repo
  git switch -qc feature/conflict
  commit_file README.md "branch side"
  git switch -q main
  commit_file README.md "main side"
  git push -q origin main
  local main_before
  main_before=$(git rev-parse origin/main)
  git switch -q feature/conflict
  # continue · (clean) · merge commit · conflict → 2 abort
  gitpush "1\n1\n2\n"
  assert_eq "$STATUS" 1 "exit code"
  assert_contains "conflict"
  assert_eq "$(branch)" "feature/conflict" "back on work branch"
  assert_eq "$(git status --porcelain)" "" "worktree"
  assert_eq "$(git rev-parse origin/main)" "$main_before" "origin/main untouched"
}

# ---------- dry run ----------

test_dry_run_changes_nothing() {
  new_repo
  echo "x" >x.txt
  gitpush "1\n1\ndemo\n1\nmsg\n3\n" --dry-run
  assert_eq "$STATUS" 0 "exit code"
  assert_contains "dry-run"
  [[ $OUT != *"✔ Committed"* && $OUT != *"✔ Pushed"* ]] || fail "dry-run claims a success it did not perform"
  assert_eq "$(branch)" "main" "branch"
  assert_not_cmd git show-ref --verify refs/heads/feature/demo
  assert_eq "$(git rev-list --count HEAD)" 1 "commits"
  assert_not_cmd remote_has_branch feature/demo
}

# ---------- pure functions ----------

test_unit_next_version() {
  # shellcheck source=git-push.sh
  source "$GITPUSH"
  assert_eq "$(next_version v1.2.3 patch)" v1.2.4
  assert_eq "$(next_version v1.2.3 minor)" v1.3.0
  assert_eq "$(next_version v1.2.3 major)" v2.0.0
  assert_eq "$(next_version "" minor)" v0.1.0
  assert_eq "$(next_version 1.9.9 patch)" 1.9.10
  assert_eq "$(next_version v1.2.3-rc.1 patch)" v1.2.4
  assert_eq "$(next_version v1.08.0 minor)" v1.9.0
}

test_unit_slugify() {
  # shellcheck source=git-push.sh
  source "$GITPUSH"
  assert_eq "$(slugify "User Auth")" user-auth
  assert_eq "$(slugify "  --Fix   THE bug!! ")" fix-the-bug
  assert_eq "$(slugify "api/v2.1")" api-v2.1
  assert_eq "$(slugify "!!!")" ""
}

test_unit_conventional_message() {
  # shellcheck source=git-push.sh
  source "$GITPUSH"
  assert_eq "$(conventional_message feature "add x")" "feat: add x"
  assert_eq "$(conventional_message hotfix "y")" "fix: y"
  assert_eq "$(conventional_message release "1.0")" "chore: 1.0"
  assert_eq "$(conventional_message "" "z")" "z"
  assert_eq "$(conventional_message feature "docs: readme")" "docs: readme"
  assert_eq "$(conventional_message feature "feat!: drop node 18")" "feat!: drop node 18"
  # shellcheck disable=SC2034 # read by the sourced conventional_message
  CONVENTIONAL=0
  assert_eq "$(conventional_message feature "raw")" "raw"
}

# ---------- runner ----------

passed=0
failed=0
for t in $(declare -F | awk '{print $3}' | grep '^test_'); do
  [[ -z $FILTER || $t == *"$FILTER"* ]] || continue
  if (cd "$TMP_ROOT" && "$t"); then
    printf '  ✔ %s\n' "$t"
    passed=$((passed + 1))
  else
    printf '  ✖ %s\n' "$t"
    failed=$((failed + 1))
  fi
done
printf '\n%d passed, %d failed\n' "$passed" "$failed"
[[ $failed -eq 0 ]]
