#!/bin/sh
# release/build.sh <os> <arch> <out-dir>
#
# Builds the wt release package for one platform, as Homebrew and install.sh
# install it: bin/wt, libexec/, install.sh, pins.env, VERSION and the docs,
# with git-coworktree and cargo-gc built from third_party/ into tools/bin, and
# the license texts of both and of every module and crate they link into
# licenses/. Writes <out-dir>/wt-<os>-<arch>.tar.gz.
#
# <os>-<arch> is darwin-arm64, darwin-amd64, linux-amd64 or linux-arm64. Linux
# binaries are static (musl), so they run on any distribution.
# Needs python3, go (as new as git-coworktree's go.mod asks) and cargo; it adds
# the Rust target with rustup if it's missing. It downloads nothing else.

set -eu

[ $# -eq 3 ] || {
	echo "usage: release/build.sh <os> <arch> <out-dir>" >&2
	exit 1
}
os=$1 arch=$2
mkdir -p "$3"
out=$(cd "$3" && pwd -P)
root=$(cd "$(dirname "$0")/.." && pwd -P)
# shellcheck source=SCRIPTDIR/../pins.env
. "$root/pins.env"

case $os-$arch in
darwin-arm64) rust_target=aarch64-apple-darwin ;;
darwin-amd64) rust_target=x86_64-apple-darwin ;;
linux-amd64) rust_target=x86_64-unknown-linux-musl ;;
linux-arm64) rust_target=aarch64-unknown-linux-musl ;;
*)
	echo "release/build.sh: unsupported platform $os-$arch" >&2
	exit 1
	;;
esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src=$root/third_party
pkg=$work/pkg
mkdir -p "$pkg/bin" "$pkg/libexec" "$pkg/tools/bin" "$pkg/licenses"

# Both tools build from third_party/ and its vendor/ directories, offline.
export GOFLAGS=-mod=vendor GOPROXY=off GOWORK=off
vendored() {
	"$@" --frozen --offline \
		--config 'source.crates-io.replace-with="vendored-sources"' \
		--config 'source.vendored-sources.directory="vendor"'
}

cp "$root/bin/wt" "$pkg/bin/"
cp "$root/libexec/suggest-include.sh" "$pkg/libexec/"
cp "$root/install.sh" "$root/pins.env" "$root/VERSION" "$root/LICENSE" "$root/README.md" "$root/AGENTS.md" "$pkg/"

echo "building git-coworktree for $os-$arch" >&2
(cd "$src/git-coworktree" && CGO_ENABLED=0 GOOS=$os GOARCH=$arch go build -trimpath -o "$pkg/tools/bin/git-coworktree" .)

echo "building cargo-gc for $rust_target" >&2
if command -v rustup >/dev/null 2>&1; then
	rustup target add "$rust_target" >/dev/null 2>&1 || true
fi
(cd "$src/cargo-gc" && vendored cargo build -q --release --target "$rust_target" --target-dir "$work/target")
cp "$work/target/$rust_target/release/cargo-gc" "$pkg/tools/bin/"

printf '%s\n' "$GIT_COWORKTREE_REV" >"$pkg/tools/bin/.git-coworktree.rev"
printf '%s\n' "$CARGO_GC_REV" >"$pkg/tools/bin/.cargo-gc.rev"

echo "collecting licenses" >&2
(cd "$src/git-coworktree" && GOOS=$os GOARCH=$arch go list -deps -f '{{with .Module}}{{.Path}}	{{.Version}}	{{.Dir}}{{end}}' .) |
	sort -u >"$work/go-modules.tsv"
(cd "$src/cargo-gc" && vendored cargo metadata -q --format-version 1 --filter-platform "$rust_target") >"$work/cargo-metadata.json"
python3 -I "$root/release/licenses.py" "$src" "$work/go-modules.tsv" "$work/cargo-metadata.json" "$pkg/licenses"

name=wt-$os-$arch.tar.gz
tar -czf "$out/$name" -C "$pkg" .
echo "$out/$name" >&2
