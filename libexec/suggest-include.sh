#!/bin/sh
# suggest-include: propose a .worktreeinclude from the ignored files that a
# worktree holds and the tools that made them.
#
# usage: suggest-include.sh [--write] [<path>]
#
# Reads the ignored entries in the worktree at <path> (default: the current
# directory), keeps the kinds that are known to be worth cloning into a new
# worktree and to still work there, and prints a .worktreeinclude with a comment
# on each entry. With --write, it saves the result as .worktreeinclude at the
# worktree's root, and refuses to replace one. It changes nothing else.

set -eu

die() {
	echo "suggest-include: $*" >&2
	exit 1
}

write=
dir=.
while [ $# -gt 0 ]; do
	case $1 in
	--write) write=1 ;;
	-h | --help)
		sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	--) ;;
	-*) die "unknown option: $1" ;;
	*) dir=$1 ;;
	esac
	shift
done

root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || die "not in a git work tree: $dir"
root=$(cd "$root" && pwd -P)
cd "$root"

# kib prints the size of $1 in KiB, as du counts it: a clone counts in full, so
# this is what a copy would cost.
kib() {
	du -sk -- "$1" 2>/dev/null | cut -f1
}

human() {
	awk -v k="${1:-0}" 'BEGIN {
		if (k >= 1048576) printf "%.1f GiB", k / 1048576
		else if (k >= 1024) printf "%.0f MiB", k / 1024
		else printf "%d KiB", k
	}'
}

# js_manager names the package manager of the nearest lockfile in $1 or a
# directory above it, up to the root.
js_manager() {
	d=$1
	while :; do
		# .pnp.cjs comes before yarn.lock: Yarn PnP has a yarn.lock too.
		for pair in pnpm-lock.yaml:pnpm .pnp.cjs:yarn-pnp package-lock.json:npm \
			npm-shrinkwrap.json:npm yarn.lock:yarn bun.lock:bun bun.lockb:bun; do
			if [ -e "$d/${pair%%:*}" ]; then
				echo "${pair#*:}"
				return
			fi
		done
		[ "$d" = . ] && break
		d=$(dirname -- "$d")
	done
	echo "no lockfile"
}

# holds_worktree reports whether the entry $1 holds another worktree, such as
# .claude/worktrees/. include never copies those.
worktrees=$(git worktree list --porcelain | sed -n 's/^worktree //p')
holds_worktree() {
	while IFS= read -r wt; do
		case "$wt/" in
		"$root/$1/"*) return 0 ;;
		esac
	done <<EOF
$worktrees
EOF
	return 1
}

nl='
'
included=
skipped=
unknown=

include() {
	included="$included# $2, $(human "$(kib "${1#/}")")$nl$1$nl$nl"
}

skip() {
	skipped="$skipped#   $1 ($(human "$(kib "${1#/}")")): $2$nl"
}

# git lists each wholly ignored directory once, with a trailing slash, and
# doesn't descend into it.
entries=$(git ls-files -z --others --ignored --exclude-standard --directory --no-empty-directory | tr '\0' '\n')

while IFS= read -r entry; do
	[ -n "$entry" ] || continue
	case $entry in
	*/) path=${entry%/} isdir=1 ;;
	*) path=$entry isdir= ;;
	esac
	base=${path##*/}
	parent=$(dirname -- "$path")

	case $base in
	.env | .env.*)
		if [ -z "$isdir" ]; then
			include "/$path" "Environment file (secrets: every new worktree gets a copy)"
			continue
		fi
		;;
	node_modules)
		manager=$(js_manager "$parent")
		case $manager in
		pnpm) skip "/$path/" "pnpm installs from its store with hard links; run pnpm install" ;;
		yarn-pnp) skip "/$path/" "Yarn PnP doesn't use node_modules" ;;
		*) include "/$path/" "JavaScript dependencies ($manager)" ;;
		esac
		continue
		;;
	.next)
		if [ -d "$path/cache" ] && ls "$parent"/next.config.* >/dev/null 2>&1; then
			include "/$path/cache/" "Next.js build cache"
			continue
		fi
		;;
	target)
		if [ -f "$parent/Cargo.toml" ]; then
			include "/$path/" "Cargo build output: dependencies don't rebuild"
			continue
		fi
		;;
	Pods)
		if [ -f "$parent/Podfile.lock" ]; then
			include "/$path/" "CocoaPods dependencies"
			continue
		fi
		;;
	esac

	if [ -n "$isdir" ] && [ -f "$path/pyvenv.cfg" ]; then
		skip "/$path/" "a Python venv keeps absolute paths to this worktree, so a copy would run this worktree's packages"
		continue
	fi

	holds_worktree "$path" && continue

	size=$(kib "$path")
	if [ "${size:-0}" -ge 1024 ]; then
		unknown="$unknown$size /$entry$nl"
	fi
done <<EOF
$entries
EOF

out=$(
	echo "# .worktreeinclude: ignored files that \"git coworktree add\" places in new"
	echo "# worktrees, as copy-on-write clones where the file system can clone."
	echo "# Suggested by contrib/suggest-include. Review it before you commit it."
	echo
	if [ -n "$included" ]; then
		printf '%s' "$included"
	else
		echo "# Nothing known to be worth cloning."
		echo
	fi
	if [ -n "$skipped" ]; then
		echo "# Left out:"
		printf '%s' "$skipped"
		echo
	fi
	if [ -n "$unknown" ]; then
		echo "# Ignored, 1 MiB or more, and of no kind this script knows. Add one if"
		echo "# it still works from another directory:"
		printf '%s' "$unknown" | sort -rn | head -n 10 | while read -r size name; do
			echo "#   $name ($(human "$size"))"
		done
	fi
)

if [ -z "$write" ]; then
	printf '%s\n' "$out"
	exit 0
fi

[ -e .worktreeinclude ] && die "$root/.worktreeinclude exists; not replacing it"
printf '%s\n' "$out" >.worktreeinclude
echo "wrote $root/.worktreeinclude" >&2
