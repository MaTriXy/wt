#!/bin/sh
# install.sh: install wt for the current user, without sudo.
#
# usage: install.sh [--version <v>] [--from-source [--with-rust]]
#                   [--bin-dir <dir>] [--force]
#
#   --version <v>     install release <v> (default: the latest release)
#   --from-source     build git-coworktree and cargo-gc from the sources in
#                     this repository's third_party/ instead
#   --with-rust       with --from-source: install Rust with rustup when cargo
#                     is missing, so cargo-gc is built too
#   --bin-dir <dir>   where to link the wt command (default: $WT_BIN_DIR, else
#                     the one used last time, else ~/.local/bin)
#   --force           reinstall the release, or rebuild the tools, even if
#                     they're current
#   --require-provenance
#                     fail unless the release's build provenance is verified
#
# By default it downloads the release package for this platform (macOS or
# Linux, on arm64 or x86_64), checks it against the release's checksums.txt,
# verifies its build provenance when the GitHub CLI (gh) is signed in, unpacks it into $WT_HOME (default ~/.local/share/wt) and links wt into the bin
# directory. The package holds git-coworktree and cargo-gc built, so this needs
# only git 2.36 or later, curl and tar.
#
# Run from a clone of wt, or given --from-source, it builds the two tools from
# third_party/ instead, cloning $WT_REPO (default MaTriXy/wt) into $WT_HOME
# first when not run from a clone. That also needs:
#
#   Go                   for git-coworktree. If go is missing or older than
#                        its go.mod asks, the Go in pins.env is downloaded,
#                        checked against its SHA-256, used and deleted.
#   Rust (cargo, cc)     optional, for cargo-gc. Without it, wt works and
#                        "wt cargo" runs plain cargo. --with-rust installs it.
#
# It changes no shell startup file: when the bin directory isn't on PATH, it
# prints the line to add.
#
#   curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/install.sh | sh
#
# Homebrew users can instead: brew install matrixy/tap/wt

set -eu

WT_REPO=${WT_REPO:-MaTriXy/wt}
# Where release packages are downloaded from: <base>/v<version>/<file>.
github_download=https://github.com/$WT_REPO/releases/download
WT_DOWNLOAD=${WT_DOWNLOAD:-$github_download}
bin_dir=${WT_BIN_DIR:-}
version=
from_source=
with_rust=
force=
require_provenance=

say() {
	echo "wt install: $*" >&2
}

die() {
	echo "wt install: error: $*" >&2
	exit 1
}

have() {
	command -v "$1" >/dev/null 2>&1
}

while [ $# -gt 0 ]; do
	case $1 in
	--from-source) from_source=1 ;;
	--with-rust) with_rust=1 ;;
	--force) force=1 ;;
	--require-provenance) require_provenance=1 ;;
	--bin-dir | --version)
		[ $# -ge 2 ] || die "$1 needs a value"
		case $1 in --bin-dir) bin_dir=$2 ;; *) version=$2 ;; esac
		shift
		;;
	--bin-dir=*) bin_dir=${1#--bin-dir=} ;;
	--version=*) version=${1#--version=} ;;
	-h | --help)
		awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"
		exit 0
		;;
	*) die "unknown option: $1; see: install.sh --help" ;;
	esac
	shift
done
version=${version#v}

# version_ge succeeds if dotted version $1 is at least $2.
version_ge() {
	awk -v a="$1" -v b="$2" 'BEGIN {
		n = split(a, x, "."); m = split(b, y, ".")
		for (i = 1; i <= (n > m ? n : m); i++) {
			if (x[i] + 0 > y[i] + 0) exit 0
			if (x[i] + 0 < y[i] + 0) exit 1
		}
		exit 0
	}'
}

case $(uname -s) in
Darwin) os=darwin ;;
Linux) os=linux ;;
*) die "$(uname -s) isn't supported; wt needs macOS or Linux" ;;
esac
case $(uname -m) in
arm64 | aarch64) arch=arm64 ;;
x86_64 | amd64) arch=amd64 ;;
*) die "$(uname -m) isn't supported; wt needs arm64 or x86_64" ;;
esac

# Hints name the usual way to get a tool on this system.
hint() {
	case $os:$1 in
	darwin:git) echo "xcode-select --install, or: brew install git" ;;
	darwin:*) echo "brew install $1" ;;
	linux:cc) echo "your package manager, e.g. sudo apt install build-essential" ;;
	linux:*) echo "your package manager, e.g. sudo apt install $1" ;;
	esac
}

need() {
	have "$1" || die "$1 is missing; install it with: $(hint "$1")"
}

sha256() {
	if have sha256sum; then
		sha256sum "$1" | cut -d ' ' -f 1
	elif have shasum; then
		shasum -a 256 "$1" | cut -d ' ' -f 1
	else
		die "neither sha256sum nor shasum is installed, so downloads can't be checked"
	fi
}

# download fetches URL $1 to file $2 over HTTPS, or from a file: URL in tests.
download() {
	curl -fsSL --proto '=https,file' --proto-redir '=https' --tlsv1.2 -o "$2" "$1"
}

# --- git -------------------------------------------------------------------

need git
git_version=$(git --version 2>/dev/null | sed -n 's/^git version \([0-9][0-9.]*\).*/\1/p')
[ -n "$git_version" ] || die "git doesn't run; install it with: $(hint git)"
version_ge "$git_version" 2.36 ||
	die "git $git_version is too old; wt needs 2.36 or later: $(hint git)"

# --- what to install, and where ----------------------------------------------

# resolve_bin_dir defaults bin_dir to the one recorded by the last install.
resolve_bin_dir() {
	[ -n "$bin_dir" ] || bin_dir=$(cat "$WT_ROOT/tools/.bin-dir" 2>/dev/null) || true
	bin_dir=${bin_dir:-$HOME/.local/bin}
}

# here is the directory of this script when it runs from a file, as in a clone
# or an install; piped to sh, $0 is the shell, and here is empty.
here=
case $0 in
*/install.sh | install.sh) here=$(cd "$(dirname "$0")" && pwd -P) ;;
esac

if [ -n "$here" ] && [ -d "$here/third_party" ] && [ -x "$here/bin/wt" ]; then
	mode=source # a clone
	WT_ROOT=$here
elif [ -n "$here" ] && [ -f "$here/.installed-by" ] && [ -z "$from_source" ]; then
	mode=package # wt install or wt update, in a package this script unpacked
	WT_ROOT=$here
else
	WT_ROOT=${WT_HOME:-$HOME/.local/share/wt}
	mode=package
	if [ -d "$WT_ROOT/.git" ] || [ -n "$from_source" ]; then
		if [ ! -d "$WT_ROOT/.git" ]; then
			[ ! -e "$WT_ROOT" ] ||
				die "$WT_ROOT exists and isn't a clone of wt; remove it, or set WT_HOME"
			say "cloning $WT_REPO into $WT_ROOT"
			mkdir -p "$(dirname "$WT_ROOT")"
			git clone -q "https://github.com/$WT_REPO.git" "$WT_ROOT" ||
				die "can't clone https://github.com/$WT_REPO.git"
		fi
		resolve_bin_dir
		exec sh "$WT_ROOT/install.sh" ${with_rust:+--with-rust} ${force:+--force} --bin-dir "$bin_dir"
	fi
fi
resolve_bin_dir

# --- a release package ---------------------------------------------------------

# verify_provenance checks, with the GitHub CLI, that $WT_REPO's release.yml
# built package $1 from tag v$version. The SHA-256 check alone trusts the
# release, whose checksums.txt sits next to the package; provenance is signed by
# GitHub Actions. Without gh signed in it says so and goes on, unless
# --require-provenance was given.
verify_provenance() {
	why=
	if [ "$WT_DOWNLOAD" != "$github_download" ]; then
		why="it comes from $WT_DOWNLOAD"
	elif ! version_ge "$version" 0.2.0; then
		why="wt $version predates build provenance"
	elif ! have gh || ! gh auth status >/dev/null 2>&1; then
		why="the GitHub CLI (gh) isn't installed and signed in"
	fi
	if [ -n "$why" ]; then
		[ -z "$require_provenance" ] || die "can't verify the build provenance of ${1##*/}: $why"
		say "checked the SHA-256, not the build provenance: $why"
		return
	fi
	gh attestation verify "$1" -R "$WT_REPO" \
		--signer-workflow "$WT_REPO/.github/workflows/release.yml" \
		--source-ref "refs/tags/v$version" >/dev/null 2>&1 ||
		die "${1##*/} has no valid build provenance from $WT_REPO's release.yml at v$version; not using it"
	say "verified build provenance: $WT_REPO release.yml built it from v$version"
}

# install_package installs release $version, or the latest, into $WT_ROOT,
# replacing an earlier install from this script.
install_package() {
	[ -z "$with_rust" ] || say "ignoring --with-rust: the release includes cargo-gc"
	need curl
	need tar
	if [ -z "$version" ]; then
		latest=$(curl -fsSLI --proto '=https' --tlsv1.2 -o /dev/null -w '%{url_effective}' \
			"https://github.com/$WT_REPO/releases/latest") ||
			die "can't reach https://github.com/$WT_REPO/releases/latest"
		version=${latest##*/tag/v}
	fi
	case $version in
	'' | *[!0-9.]*) die "can't tell the release version ('$version'); pass --version" ;;
	esac

	if [ -z "$force" ] && [ -f "$WT_ROOT/.installed-by" ] &&
		[ "$(cat "$WT_ROOT/VERSION" 2>/dev/null)" = "$version" ]; then
		say "wt $version is installed; --force reinstalls it"
		return
	fi
	if [ -e "$WT_ROOT" ] && [ ! -f "$WT_ROOT/.installed-by" ]; then
		die "$WT_ROOT exists and isn't a wt install; remove it, or set WT_HOME"
	fi

	name=wt-$os-$arch.tar.gz
	url=$WT_DOWNLOAD/v$version
	new=$WT_ROOT.new.$$
	mkdir -p "$new/pkg"
	trap 'rm -rf "$new"' EXIT
	say "downloading wt $version for $os-$arch"
	download "$url/$name" "$new/$name" || die "can't download $url/$name"
	download "$url/checksums.txt" "$new/checksums.txt" || die "can't download $url/checksums.txt"
	want=$(awk -v n="$name" '$2 == n || $2 == "*" n { print $1 }' "$new/checksums.txt")
	[ -n "$want" ] || die "checksums.txt of wt $version doesn't list $name"
	got=$(sha256 "$new/$name")
	[ "$got" = "$want" ] || die "$name has SHA-256 $got, not $want; not using it"
	verify_provenance "$new/$name"

	tar -xzf "$new/$name" -C "$new/pkg"
	if [ ! -x "$new/pkg/bin/wt" ] || [ ! -x "$new/pkg/tools/bin/git-coworktree" ]; then
		die "$name lacks bin/wt or git-coworktree"
	fi
	echo install.sh >"$new/pkg/.installed-by"
	if [ -e "$WT_ROOT" ]; then
		mv "$WT_ROOT" "$new/old"
	fi
	mv "$new/pkg" "$WT_ROOT"
	rm -rf "$new"
	trap - EXIT
	say "installed wt $version in $WT_ROOT"
}

# --- built from third_party/ ---------------------------------------------------

# install_source builds the tools from third_party/ into tools/bin.
install_source() {
	[ -z "$version" ] || die "--version is for release installs; a clone builds what it has checked out"
	# shellcheck source=pins.env
	. "$WT_ROOT/pins.env"
	build=$WT_ROOT/.build
	tools=$WT_ROOT/tools/bin
	src=$WT_ROOT/third_party
	mkdir -p "$build" "$tools"

	# --- git-coworktree, built with Go

	if built git-coworktree "$GIT_COWORKTREE_REV"; then
		say "git-coworktree is built at its pin; --force rebuilds it"
	else
		build_git_coworktree
	fi

	# --- cargo-gc, built with Rust

	if ! have cargo && [ -x "${CARGO_HOME:-$HOME/.cargo}/bin/cargo" ]; then
		PATH=${CARGO_HOME:-$HOME/.cargo}/bin:$PATH
		rust_path_hint=${CARGO_HOME:-$HOME/.cargo}/bin
	fi
	if ! have cargo && [ -n "$with_rust" ]; then
		need curl
		say "installing Rust with rustup (https://rustup.rs)"
		log=$build/rustup.log
		if ! curl -fsSL --proto '=https' --tlsv1.2 https://sh.rustup.rs |
			sh -s -- -y --profile minimal --no-modify-path >"$log" 2>&1; then
			cat "$log" >&2
			die "rustup failed"
		fi
		rm -f "$log"
		PATH=${CARGO_HOME:-$HOME/.cargo}/bin:$PATH
		rust_path_hint=${CARGO_HOME:-$HOME/.cargo}/bin
	fi

	gc_skipped=
	if built cargo-gc "$CARGO_GC_REV"; then
		say "cargo-gc is built at its pin; --force rebuilds it"
	elif ! have cargo; then
		gc_skipped="cargo is missing, so cargo-gc isn't built and wt cargo runs plain cargo. For Rust projects, run: $WT_ROOT/install.sh --with-rust"
	else
		rust_needed=$(sed -n 's/^rust-version *= *"\([0-9.]*\)".*/\1/p' "$src/cargo-gc/Cargo.toml")
		rust_have=$(rustc --version 2>/dev/null | sed -n 's/^rustc \([0-9][0-9.]*\).*/\1/p')
		if [ -n "$rust_needed" ] && ! version_ge "${rust_have:-0}" "$rust_needed"; then
			gc_skipped="rustc ${rust_have:-?} is older than the $rust_needed that cargo-gc needs, so cargo-gc isn't built. Run rustup update, then this again"
		elif ! have cc; then
			gc_skipped="cc (a C linker) is missing, so cargo-gc isn't built: $(hint cc), then run this again"
		else
			say "building cargo-gc with rustc $rust_have"
			(cd "$src/cargo-gc" && cargo build -q --release --frozen --offline \
				--config 'source.crates-io.replace-with="vendored-sources"' \
				--config 'source.vendored-sources.directory="vendor"' \
				--target-dir "$build/cargo-gc-target")
			cp "$build/cargo-gc-target/release/cargo-gc" "$tools/cargo-gc.new"
			put cargo-gc "$CARGO_GC_REV"
			rm -rf "$build/cargo-gc-target"
		fi
	fi
	[ -z "$gc_skipped" ] || say "$gc_skipped"
}

# built succeeds if tool $1 in tools/bin was built at commit $2 and --force
# wasn't given.
built() {
	[ -z "$force" ] && [ -x "$tools/$1" ] && [ "$(cat "$tools/.$1.rev" 2>/dev/null)" = "$2" ]
}

# put moves a new build of tool $1 into tools/bin and records commit $2.
put() {
	mv -f "$tools/$1.new" "$tools/$1"
	printf '%s\n' "$2" >"$tools/.$1.rev"
}

build_git_coworktree() {
	go_needed=$(sed -n 's/^go \([0-9][0-9.]*\).*/\1/p' "$src/git-coworktree/go.mod")
	go_ok=
	if have go; then
		go_have=$(cd / && GOTOOLCHAIN=local go env GOVERSION 2>/dev/null | sed 's/^go//')
		if [ -n "$go_have" ] && version_ge "$go_have" "$go_needed"; then
			go_ok=1
			say "using go $go_have"
		else
			say "go ${go_have:-?} is older than the $go_needed that git-coworktree needs"
		fi
	fi

	bootstrap=$build/go-bootstrap
	if [ -z "$go_ok" ]; then
		version_ge "$GO_VERSION" "$go_needed" ||
			die "pins.env has Go $GO_VERSION, but git-coworktree needs $go_needed; update GO_VERSION and its checksums"
		eval "want=\${GO_SHA256_${os}_${arch}:-}"
		# shellcheck disable=SC2154 # set by the eval above.
		[ -n "$want" ] || die "pins.env has no Go checksum for $os-$arch"
		need curl
		need tar
		tarball=go$GO_VERSION.$os-$arch.tar.gz
		say "downloading Go $GO_VERSION for this build only"
		rm -rf "$bootstrap"
		mkdir -p "$bootstrap"
		download "https://go.dev/dl/$tarball" "$bootstrap/$tarball" ||
			die "can't download https://go.dev/dl/$tarball"
		got=$(sha256 "$bootstrap/$tarball")
		[ "$got" = "$want" ] || die "$tarball has SHA-256 $got, not $want; not using it"
		tar -xzf "$bootstrap/$tarball" -C "$bootstrap"
		rm -f "$bootstrap/$tarball"
	fi

	say "building git-coworktree"
	(
		cd "$src/git-coworktree"
		go=go
		if [ -z "$go_ok" ]; then
			go=$bootstrap/go/bin/go
			export GOPATH="$bootstrap/path" GOCACHE="$bootstrap/cache"
		fi
		# The dependencies are in vendor/; nothing is downloaded.
		GOTOOLCHAIN=local GOFLAGS=-mod=vendor GOPROXY=off GOWORK=off CGO_ENABLED=0 \
			"$go" build -trimpath -o "$tools/git-coworktree.new" .
	)
	put git-coworktree "$GIT_COWORKTREE_REV"
	rm -rf "$bootstrap"
}

case $mode in
package) install_package ;;
source) install_source ;;
esac

# --- the wt command --------------------------------------------------------

mkdir -p "$bin_dir"
link=$bin_dir/wt
if [ -e "$link" ] && [ ! -L "$link" ]; then
	die "$link exists and isn't a link; move it away or pass --bin-dir"
fi
ln -sfn "$WT_ROOT/bin/wt" "$link"
mkdir -p "$WT_ROOT/tools"
printf '%s\n' "$bin_dir" >"$WT_ROOT/tools/.bin-dir"
say "linked $link -> $WT_ROOT/bin/wt"

path_add=
case ":$PATH:" in
*":$bin_dir:"*) ;;
*) path_add=$bin_dir ;;
esac
if [ -n "${rust_path_hint:-}" ]; then
	path_add=${path_add:+$path_add:}$rust_path_hint
fi
if [ -n "$path_add" ]; then
	case ${SHELL:-} in
	*/zsh) rc=$HOME/.zshrc ;;
	*/bash) rc=$HOME/.bashrc ;;
	*) rc='your shell startup file' ;;
	esac
	say "add to PATH, in $rc:"
	echo "  export PATH=\"$path_add:\$PATH\"" >&2
fi

say "done; check it with: wt doctor"
