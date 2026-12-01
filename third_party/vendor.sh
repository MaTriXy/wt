#!/bin/sh
# third_party/vendor.sh: rewrite third_party/git-coworktree and
# third_party/cargo-gc from the commits pins.env names, with their Go and Rust
# dependencies in vendor/, so that install.sh --from-source and release/build.sh
# build from this repository alone.
#
# Each tool's directory is its repository's tree at the pinned commit, unchanged,
# plus vendor/. Crates that none of wt's platforms compile, such as windows-sys,
# keep their Cargo.toml and license files but lose their code; see
# third_party/stub_crates.py.
#
# Run it after changing a pin, review the diff, then commit with
# `git add -f third_party`: the tools' own .gitignore files would otherwise hide
# the vendored files they match. CI runs it and fails if anything changes.
#
# Needs git, go (as new as git-coworktree's go.mod asks), cargo, python3 and the
# network.

set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
tp=$root/third_party
# shellcheck source=SCRIPTDIR/../pins.env
. "$root/pins.env"

# The Rust targets of the platforms release/build.sh builds.
targets="aarch64-apple-darwin x86_64-apple-darwin aarch64-unknown-linux-musl x86_64-unknown-linux-musl"

die() {
	echo "third_party/vendor.sh: $*" >&2
	exit 1
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# checkout writes the tree of commit $3 of repository $2 to third_party/$1.
checkout() {
	git clone -q --filter=blob:none --no-checkout "$2" "$work/$1"
	[ "$(git -C "$work/$1" rev-parse -q --verify "$3^{commit}")" = "$3" ] ||
		die "$2 has no commit $3"
	rm -rf "${tp:?}/$1"
	mkdir -p "$tp/$1"
	git -C "$work/$1" archive "$3" | tar -x -C "$tp/$1"
	echo "$1: $2 at $3" >&2
}

checkout git-coworktree "$GIT_COWORKTREE_REPO" "$GIT_COWORKTREE_REV"
checkout cargo-gc "$CARGO_GC_REPO" "$CARGO_GC_REV"

echo "git-coworktree: go mod vendor" >&2
(cd "$tp/git-coworktree" && GOWORK=off GOFLAGS=-mod=mod go mod vendor)

echo "cargo-gc: cargo vendor" >&2
(cd "$tp/cargo-gc" && cargo vendor -q --locked vendor >/dev/null)

# Map each vendored crate to its directory, then list the crates each target
# compiles, through the vendored sources.
cd "$tp/cargo-gc"
metadata() {
	cargo metadata -q --format-version 1 --frozen --offline "$@" \
		--config 'source.crates-io.replace-with="vendored-sources"' \
		--config 'source.vendored-sources.directory="vendor"'
}
metadata >"$work/all.json"
for t in $targets; do
	metadata --filter-platform "$t" >"$work/$t.json"
done
cd "$root"
python3 -I "$tp/stub_crates.py" "$tp/cargo-gc/vendor" "$work/all.json" "$work"/*-*-*.json

ignored=$(git -C "$root" ls-files --others --ignored --exclude-standard -- third_party)
if [ -n "$ignored" ]; then
	echo "third_party/vendor.sh: these files are ignored by a .gitignore in third_party; add them with git add -f:" >&2
	printf '  %s\n' "$ignored" >&2
fi
echo "done; review: git status third_party" >&2
