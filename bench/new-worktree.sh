#!/bin/sh
# new-worktree.sh <source-worktree> <label> <include-lines> <prep-cmd> <build-cmd>
# Makes a worktree with git coworktree add, runs prep and build in it, prints
# one TSV row (label, add s, prep s, build s, total s, disk MiB, extra), and
# removes the worktree again. <include-lines> empty means no .worktreeinclude.
set -eu
src=$1 label=$2 inc=$3 prep=$4 build=$5
dst=$(dirname "$src")/wt-$label-$$
log=$(dirname "$src")/log-$label-$$.txt
branch=bench-$label-$$

now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
avail() { sync; df -k "$src" | awk 'NR==2 { print $4 }'; }

rm -f "$src/.worktreeinclude"
[ -z "$inc" ] || printf '%s\n' "$inc" >"$src/.worktreeinclude"

f0=$(avail)
t0=$(now)
git -C "$src" coworktree add -q -b "$branch" "$dst" >"$log" 2>&1
t1=$(now)
(cd "$dst" && sh -c "$prep") >>"$log" 2>&1
t2=$(now)
(cd "$dst" && sh -c "$build") >>"$log" 2>&1
t3=$(now)
f1=$(avail)

extra=$(grep -c '^ *Compiling ' "$log" || true)
awk -v l="$label" -v a="$t0" -v b="$t1" -v c="$t2" -v d="$t3" -v f0="$f0" -v f1="$f1" -v x="$extra" \
	'BEGIN { printf "%s\t%.2f\t%.2f\t%.2f\t%.2f\t%.0f\t%s\n", l, b-a, c-b, d-c, d-a, (f0-f1)/1024, x }'

git -C "$src" worktree remove --force "$dst"
git -C "$src" branch -q -D "$branch"
rm -f "$src/.worktreeinclude" "$log"
