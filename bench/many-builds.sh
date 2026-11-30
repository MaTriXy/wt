#!/bin/sh
# many-builds.sh <source> <label> <native|cow> <build-cmd> [worktrees]
# Makes <worktrees> worktrees of <source> at bench-base, and in each one checks
# out and builds every first-parent commit up to bench-tip. Prints one TSV row:
# label, seconds, disk MiB (df), crates compiled, logical target MiB (du), and
# the version the last build reports. Then removes the worktrees.
set -eu
src=$1 label=$2 mode=$3 build=$4 k=${5:-2}
top=$(dirname "$src")
commits=$(git -C "$src" rev-list --first-parent --reverse bench-base..bench-tip)

now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
avail() { sync; df -k "$src" | awk 'NR==2 { print $4 }'; }

rm -f "$src/.worktreeinclude"
[ "$mode" = cow ] && echo "/target/" >"$src/.worktreeinclude"

f0=$(avail)
t0=$(now)
i=1
while [ "$i" -le "$k" ]; do
	wt=$top/wt-$label-$i
	log=$top/log-$label-$i.txt
	if [ "$mode" = cow ]; then
		git -C "$src" coworktree add -q --detach "$wt" bench-base >"$log" 2>&1
	else
		git -C "$src" worktree add -q --detach "$wt" bench-base >"$log" 2>&1
	fi
	[ -z "${POST_ADD:-}" ] || (cd "$wt" && SRC="$src" sh -c "$POST_ADD") >>"$log" 2>&1
	(cd "$wt" && sh -c "$build") >>"$log" 2>&1
	for c in $commits; do
		git -C "$wt" checkout -q --detach "$c"
		(cd "$wt" && sh -c "$build") >>"$log" 2>&1
	done
	i=$((i + 1))
done
t1=$(now)
f1=$(avail)

compiled=$(cat "$top"/log-"$label"-[0-9]*.txt | grep -c '^ *Compiling ' || true)
logical=$(du -skc "$top"/wt-"$label"-[0-9]*/target | tail -1 | cut -f1)
version=$("$top/wt-$label-1/target/debug/rg" --version | head -1)
awk -v l="$label" -v a="$t0" -v b="$t1" -v f0="$f0" -v f1="$f1" -v c="$compiled" -v lg="$logical" -v v="$version" \
	'BEGIN { printf "%s\t%.0f\t%.0f\t%s\t%.0f\t%s\n", l, b-a, (f0-f1)/1024, c, lg/1024, v }'

i=1
while [ "$i" -le "$k" ]; do
	git -C "$src" worktree remove --force "$top/wt-$label-$i"
	i=$((i + 1))
done
rm -f "$src/.worktreeinclude"
