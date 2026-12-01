#!/bin/sh
# End-to-end test of wt. Needs wt installed with cargo-gc, and cargo on PATH.
# Tests this clone's bin/wt, or the wt that $WT names, such as a Homebrew one.
# Works in a temporary directory and removes it.
set -eu

WT=${WT:-$(cd "$(dirname "$0")/.." && pwd -P)/bin/wt}
# Resolved, because git reports real paths: on macOS, mktemp's /var is a symlink.
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
pass=0

ok() {
	pass=$((pass + 1))
	echo "ok $pass - $1"
}

fail() {
	echo "FAIL - $1" >&2
	exit 1
}

check() {
	desc=$1
	shift
	if "$@" >/dev/null 2>&1; then ok "$desc"; else fail "$desc"; fi
}

refuse() {
	desc=$1
	shift
	if "$@" >/dev/null 2>&1; then fail "$desc"; else ok "$desc"; fi
}

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
src=$tmp/app
cargo new -q --vcs git "$src"
cd "$src"
printf '/target/\nnode_modules/\n.env\n' >.gitignore
echo '{}' >package.json
touch package-lock.json
mkdir -p node_modules/left-pad
echo 'module.exports = 1' >node_modules/left-pad/index.js
echo 'SECRET=1' >.env
git add -A
git commit -qm init
"$WT" cargo build -q

# shellcheck disable=SC2016 # $1 expands in the inner shell.
check "wt version prints the version" sh -c '"$1" version | grep -q "^wt [0-9]"' _ "$WT"
check "source build leaves cargo-gc records" test -d target/debug/.cargo-gc
check "wt init --write writes .worktreeinclude" "$WT" init --write
# shellcheck disable=SC2016 # $1 expands in the inner shell.
check "wt agents prints a section that names wt new" sh -c '"$1" agents | grep -q "wt new <name>"' _ "$WT"
for entry in /target/ /node_modules/ /.env; do
	check "suggestion lists $entry" grep -qx "$entry" .worktreeinclude
done

path=$("$WT" new feat 2>/dev/null | tail -n 1)
check "wt new prints the path in <repo>.worktrees" test "$path" = "$src.worktrees/feat"
check "new worktree is on branch wt/feat" test "$(git -C "$path" branch --show-current)" = wt/feat
check "new worktree has node_modules" test -f "$path/node_modules/left-pad/index.js"
check "new worktree has .env" test -f "$path/.env"
check "new worktree has target/" test -d "$path/target/debug"
refuse "cloned cargo-gc records are gone" test -e "$path/target/debug/.cargo-gc"
check "source keeps its cargo-gc records" test -d "$src/target/debug/.cargo-gc"
check "git status is clean in the new worktree" test -z "$(git -C "$path" status --porcelain)"

out=$(cd "$path" && "$WT" cargo build 2>&1)
check "wt cargo build works in the new worktree" test -x "$path/target/debug/app"
# With copy-on-write, git-coworktree clones the tracked files, so their times
# match target/ and nothing is compiled. Without it, git checks them out anew,
# so cargo compiles the worktree's own crate once, but no dependency.
compiled=$(printf '%s\n' "$out" | sed -n 's/^ *Compiling \([^ ]*\) .*/\1/p' | tr '\n' ' ')
if "$WT" doctor | grep -q '^copy-on-write: *yes'; then
	allowed=
else
	allowed='app '
fi
if [ "$compiled" = "$allowed" ]; then
	ok "cloned target/ compiled ${allowed:-nothing}"
else
	printf '%s\n' "$out" >&2
	fail "cloned target/ compiled '$compiled', expected '$allowed'"
fi
check "cargo-gc tracks the new worktree on its own" test -d "$path/target/debug/.cargo-gc"
check "its records name the new worktree's lockfile" grep -q "$path/Cargo.lock" "$path/target/debug/.cargo-gc/state.json"

refuse "wt new refuses an existing name" "$WT" new feat
refuse "wt new refuses ../x" "$WT" new ../x
refuse "wt new refuses a/b" "$WT" new a/b
refuse "wt new refuses an unknown base" "$WT" new other no-such-ref

nested=$(cd "$path" && "$WT" new from-inside 2>/dev/null | tail -n 1)
check "wt new from inside a worktree still uses <main>.worktrees" test "$nested" = "$src.worktrees/from-inside"
# shellcheck disable=SC2016 # $1 expands in the inner shell.
check "wt ls lists both" sh -c '"$1" ls | grep -q from-inside' _ "$WT"
rm_out=$("$WT" rm from-inside 2>&1)
# shellcheck disable=SC2016 # $1 expands in the inner shell.
check "wt rm from-inside says what it removed" sh -c 'printf "%s" "$1" | grep -q "removed .* and branch wt/from-inside"' _ "$rm_out"
refuse "its branch is deleted" git show-ref -q --verify refs/heads/wt/from-inside

echo change >>"$path/src/main.rs"
refuse "wt rm refuses a worktree with changes" "$WT" rm feat
check "the worktree is kept" test -d "$path"
check "wt rm --force removes it" "$WT" rm feat --force
refuse "worktree is gone" test -e "$path"

work=$("$WT" new work 2>/dev/null | tail -n 1)
echo 'fn helper() {}' >>"$work/src/main.rs"
git -C "$work" commit -qam "unmerged work"
check "wt rm removes a clean worktree with unmerged commits" "$WT" rm work
check "and keeps its unmerged branch" git show-ref -q --verify refs/heads/wt/work
refuse "the empty worktrees directory is removed" test -e "$src.worktrees"

echo "all $pass passed"
