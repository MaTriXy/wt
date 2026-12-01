# wt

[![test](https://github.com/MaTriXy/wt/actions/workflows/test.yml/badge.svg)](https://github.com/MaTriXy/wt/actions/workflows/test.yml)

Git worktrees for coding agents that cost little disk. `wt new` makes a worktree that shares disk blocks with the current one, gives it the ignored files a new worktree needs to build and run (dependencies, build caches, `.env`), and keeps Rust builds in it lean.

Website: https://matrixy.github.io/wt/

| Measured on ripgrep and a Next.js app | Plain git and cargo | wt |
|---|---|---|
| Next.js app, new worktree ready to build | 5.9 s, 493 MiB | 3.6 s, 39 MiB |
| ripgrep, new worktree built | 3.5 s, 287 MiB | 0.23 s, 1 MiB |
| ripgrep, 2 worktrees × 40 commits built | 1,219 MiB | 311 MiB |

## Install

With Homebrew, on macOS (Apple silicon or Intel) or Linux (x86_64):

```sh
brew install matrixy/tap/wt
```

Or with the install script, which builds from source and needs no sudo:

```sh
curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/install.sh | sh
```

The script clones wt into `~/.local/share/wt`, links `wt` into `~/.local/bin` and prints the `PATH` line to add if that directory isn't on `PATH`. It doesn't edit shell startup files. Before building, it checks what wt needs:

| Needs | If missing |
|---|---|
| macOS or Linux, arm64 or x86_64 | Stops. |
| git 2.36 or later | Stops, with the command that installs it. |
| Go 1.27.4 or later, to build git-coworktree | Downloads the Go in `pins.env`, checks its SHA-256, builds with it and deletes it. |
| Rust 1.89 or later and a C linker, to build cargo-gc | Skips cargo-gc and says why; `wt cargo` then runs plain cargo. `--with-rust` (`… \| sh -s -- --with-rust`) installs Rust with rustup. |

`--bin-dir` links elsewhere, and later installs remember it; `WT_HOME` clones elsewhere. `wt update` pulls the latest wt and rebuilds a tool only if its pin changed. Homebrew installs update with `brew upgrade wt` instead.

To uninstall: `brew uninstall wt`, or delete the `wt` link and `~/.local/share/wt`.

## Set up a repository

In the repository's main worktree, after installing and building once, so the files to share exist:

```sh
wt init                    # suggests a .worktreeinclude; review it: .env entries copy secrets
wt init --write            # writes it; commit it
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

wt wraps two tools, built from source at reviewed commits pinned in [`pins.env`](pins.env), and patches neither:

- [git-coworktree](https://github.com/dwisiswant0/git-coworktree) (Apache-2.0) is `git worktree add` with copy-on-write clones on APFS, btrfs and XFS. It also places the ignored files that `.worktreeinclude` lists.
- [cargo-gc](https://github.com/leostera/cargo-gc) (MIT) runs cargo and removes outdated units and superseded object files from `target/`.

What wt adds:

- **`wt init`** suggests a `.worktreeinclude` from the project's stack. It suggests `node_modules/` for npm, Yarn and Bun, but not pnpm, which hard-links from its store. It suggests `target/` for Cargo and `.next/cache/` for Next.js, and never a Python virtual environment, whose scripts name the source worktree's interpreter.
- **`wt new`** deletes the cargo-gc records that a cloned `target/` brings along. They name the source worktree's `Cargo.lock`, so cargo-gc in the new worktree would keep builds that only the source uses: measured, the two tools together then did worse (810 MiB) than cargo-gc alone (600 MiB). With the records deleted they used 311 MiB.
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
- Measured on small projects on macOS. CI runs the installer, the Homebrew install and the tests on Linux (ext4) and macOS.
- Homebrew packages exist for macOS arm64 and x86_64, and Linux x86_64. Elsewhere, use the install script.

## Develop

```sh
sh tests/test.sh           # needs wt installed with cargo-gc; 34 checks
sh release/build.sh darwin arm64 dist   # a release package, as Homebrew installs it
```

A tag `v<VERSION>` builds the packages for each platform, publishes a GitHub release and updates the formula in [MaTriXy/homebrew-tap](https://github.com/MaTriXy/homebrew-tap).

## License

MIT. Release packages also contain git-coworktree (Apache-2.0), cargo-gc (MIT) and the license texts of everything they link, in `licenses/`.
