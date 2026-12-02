#!/bin/sh
# suggest-include: propose a .worktreeinclude from the ignored files that a
# worktree holds and the tools that made them.
#
# usage: suggest-include.sh [--write] [--with-env] [<path>]
#
# Reads the ignored entries in the worktree at <path> (default: the current
# directory), keeps the kinds that are known to be worth cloning into a new
# worktree and to still work there, and prints a .worktreeinclude with a comment
# on each entry. Environment files (.env, .env.*) hold secrets, so it lists them
# only in a comment unless given --with-env. With --write, it saves the result
# as .worktreeinclude at the worktree's root, and refuses to replace one. It
# changes nothing else.

set -eu

die() {
	echo "wt init: $*" >&2
	exit 1
}

write=
with_env=
dir=.
while [ $# -gt 0 ]; do
	case $1 in
	--write) write=1 ;;
	--with-env) with_env=1 ;;
	-h | --help)
		sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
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
		case $d in
		*/*) d=${d%/*} ;;
		*) d=. ;;
		esac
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

# The loop below records each entry as a line of tab-separated fields: a kind
# (I: include, E: environment file, S: skip, U: unknown), the path to measure,
# the path as .worktreeinclude writes it, and a comment. It starts no process
# per entry: one du then measures them all, and one awk writes the result.
tab='	'
nl='
'
records=
paths=

record() {
	records="$records$1$tab$2$tab$3$tab$4$nl"
	paths="$paths$2$nl"
}

# git lists each wholly ignored directory once, with a trailing slash, and
# doesn't descend into it.
entries=$(git ls-files -z --others --ignored --exclude-standard --directory --no-empty-directory | tr '\0' '\n')

while IFS= read -r entry; do
	[ -n "$entry" ] || continue
	case $entry in
	*"$tab"*) continue ;;
	*/) path=${entry%/} isdir=1 ;;
	*) path=$entry isdir= ;;
	esac
	base=${path##*/}
	case $path in
	*/*) parent=${path%/*} ;;
	*) parent=. ;;
	esac

	case $base in
	.env | .env.*)
		if [ -z "$isdir" ]; then
			record E "$path" "/$path" "Environment file: secrets"
			continue
		fi
		;;
	node_modules)
		manager=$(js_manager "$parent")
		case $manager in
		pnpm) record S "$path" "/$path/" "pnpm installs from its store with hard links; run pnpm install" ;;
		yarn-pnp) record S "$path" "/$path/" "Yarn PnP doesn't use node_modules" ;;
		*) record I "$path" "/$path/" "JavaScript dependencies ($manager)" ;;
		esac
		continue
		;;
	.next)
		if [ -d "$path/cache" ]; then
			for config in "$parent"/next.config.*; do
				if [ -e "$config" ]; then
					record I "$path/cache" "/$path/cache/" "Next.js build cache"
					continue 2
				fi
			done
		fi
		;;
	target)
		if [ -f "$parent/Cargo.toml" ]; then
			record I "$path" "/$path/" "Cargo build output: dependencies don't rebuild"
			continue
		fi
		;;
	Pods)
		if [ -f "$parent/Podfile.lock" ]; then
			record I "$path" "/$path/" "CocoaPods dependencies"
			continue
		fi
		;;
	esac

	if [ -n "$isdir" ] && [ -f "$path/pyvenv.cfg" ]; then
		record S "$path" "/$path/" "a Python venv keeps absolute paths to this worktree, so a copy would run this worktree's packages"
		continue
	fi

	holds_worktree "$path" && continue
	record U "$path" "/$entry" ""
done <<EOF
$entries
EOF

# du counts a clone in full, so its sizes are what a copy would cost. Its lines
# come first, then a line "%", then the records.
out=$(
	{
		if [ -n "$paths" ]; then
			printf '%s' "$paths" | tr '\n' '\0' | xargs -0 du -sk -- 2>/dev/null || :
		fi
		echo %
		printf '%s' "$records"
	} | awk -F '\t' -v with_env="$with_env" '
	function human(k) {
		if (k >= 1048576) return sprintf("%.1f GiB", k / 1048576)
		if (k >= 1024) return sprintf("%.0f MiB", k / 1024)
		return sprintf("%d KiB", k)
	}
	!records && $0 == "%" { records = 1; next }
	!records { k = $1; sub(/^[^\t]*\t/, ""); size[$0] = k; next }
	{
		k = size[$2] + 0
		if ($1 == "I" || ($1 == "E" && with_env))
			inc = inc "# " $4 ", " human(k) (($1 == "E") ? "; every new worktree gets a copy" : "") "\n" $3 "\n\n"
		else if ($1 == "E")
			env = env "#   " $3 " (" human(k) ")\n"
		else if ($1 == "S")
			skip = skip "#   " $3 " (" human(k) "): " $4 "\n"
		else if ($1 == "U" && k >= 1024) {
			n++
			for (i = n; i > 1 && usize[i - 1] < k; i--) { usize[i] = usize[i - 1]; uname[i] = uname[i - 1] }
			usize[i] = k; uname[i] = $3
		}
	}
	END {
		print "# .worktreeinclude: ignored files that \"git coworktree add\" places in new"
		print "# worktrees, as copy-on-write clones where the file system can clone."
		print "# Suggested by wt init. Review it before you commit it."
		print ""
		if (inc != "") printf "%s", inc
		else { print "# Nothing known to be worth cloning."; print "" }
		if (env != "") {
			print "# Environment files hold secrets, so they are left out. To give every new"
			print "# worktree a copy, add a line with the path, or run: wt init --with-env"
			printf "%s", env
			print ""
		}
		if (skip != "") { print "# Left out:"; printf "%s", skip; print "" }
		if (n) {
			print "# Ignored, 1 MiB or more, and of no kind this script knows. Add one if"
			print "# it still works from another directory:"
			for (i = 1; i <= n && i <= 10; i++) print "#   " uname[i] " (" human(usize[i]) ")"
		}
	}'
)

if [ -z "$write" ]; then
	printf '%s\n' "$out"
	exit 0
fi

# Refuse a symbolic link too, even a dangling one, and create the file only if
# it doesn't exist (noclobber), so the write stays in this worktree.
if [ -e .worktreeinclude ] || [ -L .worktreeinclude ]; then
	die "$root/.worktreeinclude exists; not replacing it"
fi
set -C
printf '%s\n' "$out" >.worktreeinclude || die "can't create $root/.worktreeinclude"
set +C
echo "wrote $root/.worktreeinclude" >&2
