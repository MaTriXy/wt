# wt

[![test](https://github.com/MaTriXy/wt/actions/workflows/test.yml/badge.svg)](https://github.com/MaTriXy/wt/actions/workflows/test.yml)

Git worktrees for coding agents that cost little disk. `wt new` makes a worktree that shares disk blocks with the current one, gives it the ignored files a new worktree needs to build and run (dependencies, build caches and, if you choose, `.env`), and keeps Rust builds in it lean.

Website: https://matrixy.github.io/wt/

| Measured on ripgrep and a Next.js app | Plain git and cargo | wt |
|---|---|---|
| Next.js app, new worktree ready to build | 5.9 s, 493 MiB | 3.6 s, 39 MiB |
| ripgrep, new worktree built | 3.5 s, 287 MiB | 0.23 s, 1 MiB |
| ripgrep, 2 worktrees × 40 commits built | 1,219 MiB | 311 MiB |

## Install

wt runs on macOS (Apple silicon or Intel) and Linux (x86_64 or arm64, any distribution: the Linux binaries are static). Every release ships both tools prebuilt, so installing needs no Go, Rust or compiler, only git 2.36 or later.

With Homebrew:

```sh
brew install matrixy/tap/wt
```

Or with the install script, without sudo:

```sh
curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/install.sh | sh
```

The script downloads the latest release's package for this platform, checks its SHA-256 against the release's `checksums.txt`, and, if the GitHub CLI (`gh`) is signed in, verifies that the release workflow built it (`--require-provenance` makes that mandatory). It unpacks it into `~/.local/share/wt` and links `wt` into `~/.local/bin`. If that directory isn't on `PATH`, it prints the line to add; it doesn't edit shell startup files. `--version <v>` installs another release, `--bin-dir` links elsewhere (later installs remember it) and `WT_HOME` installs elsewhere. `wt update` installs the newest release; Homebrew installs update with `brew upgrade wt`.

Each release also carries [build provenance](https://github.com/MaTriXy/wt/attestations) from GitHub Actions: `gh attestation verify wt-darwin-arm64.tar.gz -R MaTriXy/wt`.

To uninstall: `brew uninstall wt`, or delete the `wt` link and `~/.local/share/wt`.

### From source

Everything wt builds is in this repository: [`third_party/`](third_party/README.md) holds git-coworktree and cargo-gc at their pinned commits, with every Go module and Rust crate they depend on, so a build downloads no source code. `… | sh -s -- --from-source` clones wt and builds there; in a clone, `sh install.sh` does the same. It checks what the build needs first:

| Needs | If missing |
|---|---|
| git 2.36 or later | Stops, with the command that installs it. |
| Go 1.27.4 or later, for git-coworktree | Downloads the Go in `pins.env`, checks its SHA-256, builds with it and deletes it. |
| Rust 1.89 or later and a C linker, for cargo-gc | Skips cargo-gc and says why; `wt cargo` then runs plain cargo. `--with-rust` installs Rust with rustup. |

In a clone, `wt update` pulls and rebuilds a tool only if its pin changed.

## Set up a repository

In the repository's main worktree, after installing and building once, so the files to share exist:

```sh
wt init                    # suggests a .worktreeinclude; review it
wt init --write            # writes it; commit it
                           # .env files hold secrets, so they're only named in a
                           # comment; --with-env includes them
wt agents >> AGENTS.md     # tells the repository's agents to use wt
```

## Use

```sh
wt new feature-x           # makes branch wt/feature-x; prints the path last
cd "$(wt new feature-y)"   # stdout is only the path
wt cargo build             # cargo gc build; plain cargo without cargo-gc
wt ls
wt rm feature-x            # refuses with changes; --force discards them
wt doctor                  # what wt finds, and whether this disk can clone files
```

Worktrees go in `<repository>.worktrees/<name>`, or under `WT_DIR`. `wt new` takes a base as its second argument (default `HEAD`). `wt rm` deletes the branch only if it's merged.

## For agents

[`AGENTS.md`](AGENTS.md) tells a coding agent how to install wt for someone, set up their repository, and work on wt itself. Point an agent at it:

```text
Install wt and set it up in this repository, following https://raw.githubusercontent.com/MaTriXy/wt/main/AGENTS.md
```

## How it works

wt wraps two tools, built from the sources in [`third_party/`](third_party/README.md) at reviewed commits pinned in [`pins.env`](pins.env), and patches neither:

- [git-coworktree](https://github.com/dwisiswant0/git-coworktree) (Apache-2.0) is `git worktree add` with copy-on-write clones on APFS, btrfs and XFS. It also places the ignored files that `.worktreeinclude` lists.
- [cargo-gc](https://github.com/leostera/cargo-gc) (MIT) runs cargo and removes outdated units and superseded object files from `target/`.

What wt adds:

- **`wt init`** suggests a `.worktreeinclude` from the project's stack. It suggests `node_modules/` for npm, Yarn and Bun, but not pnpm, which hard-links from its store. It suggests `target/` for Cargo and `.next/cache/` for Next.js, and never a Python virtual environment, whose scripts name the source worktree's interpreter. `.env` files hold secrets, so it includes them only with `--with-env`.
- **`wt new`** removes a copied entry that the new worktree's branch doesn't ignore, such as a `.env` on a branch whose `.gitignore` lacks it, so `git add -A` there can't commit it. git-coworktree checks only that the source ignores what it copies.
- **`wt new`** also deletes the cargo-gc records that a cloned `target/` brings along. They name the source worktree's `Cargo.lock`, so cargo-gc in the new worktree would keep builds that only the source uses: measured, the two tools together then did worse (810 MiB) than cargo-gc alone (600 MiB). With the records deleted they used 311 MiB.
- **`install.sh`**, **`wt agents`** and **`wt doctor`**.

## Measured gains

Apple M5 Max, APFS, warm caches. Disk is the space `df` reports used, because `du` counts a clone in full.

| Case | Plain git and cargo | wt |
|---|---|---|
| Next.js app, new worktree ready to build | 5.9 s, 493 MiB | 3.6 s, 39 MiB |
| ripgrep, new worktree built | 3.5 s, 287 MiB | 0.23 s, 1 MiB |
| ripgrep, 2 worktrees × 40 commits built | 1,219 MiB | 311 MiB (median of 3); 355 MiB (wt commands, 1 run) |

In the last case, git-coworktree alone used 969 MiB and cargo-gc alone 600 MiB. Times over the 40 commits were within noise for every setup, and runs varied by up to about ±250 MiB. Details, raw results and the scripts are in [`bench/`](bench/README.md).

## Limits

- Copy-on-write needs APFS, btrfs or XFS. Elsewhere, such as ext4, worktrees and `.worktreeinclude` entries cost their full size. A cloned `target/` still saves the dependencies, but the worktree's own crates compile once, because git checked their sources out anew.
- `wt new` resets cargo-gc records only in `target/` directories inside the worktree, not in a `CARGO_TARGET_DIR` elsewhere.
- Measured on small projects on macOS. CI builds and tests every package on its own platform, and the Homebrew and script installs on Linux (ext4) and macOS.
- No Windows: wt is a POSIX shell script.

## Develop

```sh
sh install.sh              # builds the tools from third_party/ into tools/bin
sh tests/test.sh           # needs wt installed with cargo-gc; 43 checks
sh release/build.sh darwin arm64 dist   # a release package, offline from third_party/
sh third_party/vendor.sh   # after changing a pin in pins.env: copy the new sources in
```

A tag `v<VERSION>` builds and tests the packages on each platform, publishes a GitHub release and updates the formula in [MaTriXy/homebrew-tap](https://github.com/MaTriXy/homebrew-tap).

## License

MIT. `third_party/` holds git-coworktree (Apache-2.0), cargo-gc (MIT) and their dependencies under their own licenses. Release packages contain the license texts of everything they link, in `licenses/`.
