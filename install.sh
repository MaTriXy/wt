#!/bin/sh
# install.sh: install wt for the current user, without sudo.
#
# usage: install.sh [--with-rust] [--bin-dir <dir>] [--force]
#
#   --with-rust       install Rust with rustup when cargo is missing, so
#                     cargo-gc is built too
#   --bin-dir <dir>   where to link the wt command (default: $WT_BIN_DIR,
#                     else the one used last time, else ~/.local/bin)
#   --force           rebuild the tools even if they're built at their pins
#
# It checks what wt needs, builds the pinned git-coworktree and cargo-gc from
# source into tools/bin, unless they're already built at those pins, and links
# wt into the bin directory. It changes no
# shell startup file: when the bin directory isn't on PATH, it prints the line
# to add.
#
#   git 2.36 or later    required; install it yourself if it's missing
#   Go                   needed to build git-coworktree. If go is missing or
#                        older than git-coworktree's go.mod asks, the Go in
#                        pins.env is downloaded, checked against its SHA-256,
#                        used for the build and deleted.
#   Rust (cargo, cc)     optional, for cargo-gc. Without it, wt works and
#                        "wt cargo" runs plain cargo. --with-rust installs it.
#
# Run from outside a clone (for example piped from "gh api"), it first clones
# $WT_REPO (default MaTriXy/wt) into $WT_HOME (default ~/.local/share/wt).

set -eu

WT_REPO=${WT_REPO:-MaTriXy/wt}
bin_dir=${WT_BIN_DIR:-}
with_rust=
force=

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
	--with-rust) with_rust=1 ;;
	--force) force=1 ;;
	--bin-dir)
		[ $# -ge 2 ] || die "--bin-dir needs a directory"
		bin_dir=$2
		shift
		;;
	--bin-dir=*) bin_dir=${1#--bin-dir=} ;;
	-h | --help)
		awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"
		exit 0
		;;
	*) die "unknown option: $1; see: install.sh --help" ;;
	esac
	shift
done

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

# --- git -------------------------------------------------------------------

need git
git_version=$(git --version 2>/dev/null | sed -n 's/^git version \([0-9][0-9.]*\).*/\1/p')
[ -n "$git_version" ] || die "git doesn't run; install it with: $(hint git)"
version_ge "$git_version" 2.36 ||
	die "git $git_version is too old; wt needs 2.36 or later: $(hint git)"

# --- a clone of wt ---------------------------------------------------------

# resolve_bin_dir defaults bin_dir to the one recorded by the last install.
resolve_bin_dir() {
	[ -n "$bin_dir" ] || bin_dir=$(cat "$WT_ROOT/tools/.bin-dir" 2>/dev/null) || true
	bin_dir=${bin_dir:-$HOME/.local/bin}
}

here=$(cd "$(dirname "$0")" 2>/dev/null && pwd -P) || here=
if [ -n "$here" ] && [ -x "$here/bin/wt" ] && [ -f "$here/pins.env" ]; then
	WT_ROOT=$here
else
	WT_ROOT=${WT_HOME:-$HOME/.local/share/wt}
	if [ ! -d "$WT_ROOT/.git" ]; then
		[ ! -e "$WT_ROOT" ] || die "$WT_ROOT exists and isn't a clone of wt; set WT_HOME"
		say "cloning $WT_REPO into $WT_ROOT"
		mkdir -p "$(dirname "$WT_ROOT")"
		if have gh && gh auth status >/dev/null 2>&1; then
			gh repo clone "$WT_REPO" "$WT_ROOT" -- -q
		else
			git clone -q "git@github.com:$WT_REPO.git" "$WT_ROOT" ||
				die "can't clone $WT_REPO; it's private: sign in with gh auth login, or set up an SSH key"
		fi
	fi
	resolve_bin_dir
	exec sh "$WT_ROOT/install.sh" ${with_rust:+--with-rust} ${force:+--force} --bin-dir "$bin_dir"
fi

resolve_bin_dir

# shellcheck source=pins.env
. "$WT_ROOT/pins.env"
build=$WT_ROOT/.build
tools=$WT_ROOT/tools/bin
mkdir -p "$build" "$tools"

# fetch checks out commit rev of repo in dir, and fails unless HEAD is rev.
fetch() {
	dir=$1 repo=$2 rev=$3
	[ -d "$dir/.git" ] || git clone -q "$repo" "$dir"
	if ! git -C "$dir" cat-file -e "$rev^{commit}" 2>/dev/null; then
		git -C "$dir" fetch -q origin
	fi
	git -C "$dir" -c advice.detachedHead=false checkout -q --detach "$rev"
	[ "$(git -C "$dir" rev-parse HEAD)" = "$rev" ] || die "$dir is not at $rev"
	say "$(basename "$dir") at $rev"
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

sha256() {
	if have sha256sum; then
		sha256sum "$1" | cut -d ' ' -f 1
	elif have shasum; then
		shasum -a 256 "$1" | cut -d ' ' -f 1
	else
		die "neither sha256sum nor shasum is installed, so the Go download can't be checked"
	fi
}

# --- git-coworktree, built with Go ------------------------------------------

if built git-coworktree "$GIT_COWORKTREE_REV"; then
	say "git-coworktree is built at its pin; --force rebuilds it"
else
	fetch "$build/git-coworktree" "$GIT_COWORKTREE_REPO" "$GIT_COWORKTREE_REV"
	go_needed=$(sed -n 's/^go \([0-9][0-9.]*\).*/\1/p' "$build/git-coworktree/go.mod")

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
		curl -fsSL --proto '=https' --tlsv1.2 -o "$bootstrap/$tarball" "https://go.dev/dl/$tarball" ||
			die "can't download https://go.dev/dl/$tarball"
		got=$(sha256 "$bootstrap/$tarball")
		[ "$got" = "$want" ] || die "$tarball has SHA-256 $got, not $want; not using it"
		tar -xzf "$bootstrap/$tarball" -C "$bootstrap"
		rm -f "$bootstrap/$tarball"
	fi

	say "building git-coworktree"
	(
		cd "$build/git-coworktree"
		go=go
		if [ -z "$go_ok" ]; then
			go=$bootstrap/go/bin/go
			export GOTOOLCHAIN=local GOPATH="$bootstrap/path" GOCACHE="$bootstrap/cache" GOFLAGS=-modcacherw
		fi
		CGO_ENABLED=0 "$go" build -trimpath -o "$tools/git-coworktree.new" .
	)
	put git-coworktree "$GIT_COWORKTREE_REV"
	rm -rf "$bootstrap"
fi

# --- cargo-gc, built with Rust ---------------------------------------------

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
	fetch "$build/cargo-gc" "$CARGO_GC_REPO" "$CARGO_GC_REV"
	rust_needed=$(sed -n 's/^rust-version *= *"\([0-9.]*\)".*/\1/p' "$build/cargo-gc/Cargo.toml")
	rust_have=$(rustc --version 2>/dev/null | sed -n 's/^rustc \([0-9][0-9.]*\).*/\1/p')
	if [ -n "$rust_needed" ] && ! version_ge "${rust_have:-0}" "$rust_needed"; then
		gc_skipped="rustc ${rust_have:-?} is older than the $rust_needed that cargo-gc needs, so cargo-gc isn't built. Run rustup update, then this again"
	elif ! have cc; then
		gc_skipped="cc (a C linker) is missing, so cargo-gc isn't built: $(hint cc), then run this again"
	else
		say "building cargo-gc with rustc $rust_have"
		(cd "$build/cargo-gc" && cargo build -q --release --locked --target-dir "$build/cargo-gc-target")
		cp "$build/cargo-gc-target/release/cargo-gc" "$tools/cargo-gc.new"
		put cargo-gc "$CARGO_GC_REV"
		rm -rf "$build/cargo-gc-target"
	fi
fi
[ -z "$gc_skipped" ] || say "$gc_skipped"

# --- the wt command --------------------------------------------------------

mkdir -p "$bin_dir"
link=$bin_dir/wt
if [ -e "$link" ] && [ ! -L "$link" ]; then
	die "$link exists and isn't a link; move it away or pass --bin-dir"
fi
ln -sfn "$WT_ROOT/bin/wt" "$link"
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
