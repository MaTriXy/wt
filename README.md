# wt

Git worktrees for agents that cost little disk. `wt new` makes a worktree that shares disk blocks with the current one, places the ignored files that `.worktreeinclude` lists (dependencies, build caches, `.env`), and leaves Rust builds in it to `cargo-gc`, which removes what builds can no longer use.

It wraps two tools, built from source at reviewed commits (`pins.env`):

- [git-coworktree](https://github.com/dwisiswant0/git-coworktree): `git worktree add` with copy-on-write clones on APFS, btrfs and XFS.
- [cargo-gc](https://github.com/leostera/cargo-gc): removes outdated units and superseded object files from `target/`.

Neither is patched. What wt adds:

- `install.sh`: checks what wt needs and adds what it can without sudo (see [Install](#install)).

- `wt init`: suggests a `.worktreeinclude` from the project's stack (`libexec/suggest-include.sh`).
- `wt agents`: prints a section that tells a repository's agents how to use wt.
- `wt new` deletes the cargo-gc records that a cloned `target/` brings along. They name the source worktree's `Cargo.lock`, so cargo-gc in the new worktree keeps builds that only the source still uses; measured, the two tools together then do worse than cargo-gc alone.

**Agents:** to install wt for someone or set up their repository, follow [`AGENTS.md`](AGENTS.md).

## Install

The repository is private, so sign in first with `gh auth login` (or have an SSH key on GitHub). Then:

```sh
gh repo clone MaTriXy/wt ~/.local/share/wt
~/.local/share/wt/install.sh               # add --with-rust to also install Rust
```

Or in one line, which clones into `~/.local/share/wt` itself:

```sh
gh api repos/MaTriXy/wt/contents/install.sh -H 'Accept: application/vnd.github.raw' | sh
```

The installer needs no sudo and doesn't edit shell startup files. It links `wt` into `~/.local/bin` (`--bin-dir` picks another directory, which later installs remember) and prints the `PATH` line to add if that directory isn't on `PATH`. It checks:

| Needs | If missing |
|---|---|
| macOS or Linux, arm64 or x86_64 | Stops. |
| git 2.36 or later | Stops, with the command that installs it. |
| Go, as new as git-coworktree's `go.mod` asks (1.27.4) | Downloads the Go in `pins.env`, checks its SHA-256, builds with it and deletes it. |
| Rust 1.89 or later and a C linker, for cargo-gc | Skips cargo-gc and says why; `wt cargo` then runs plain cargo. `--with-rust` installs Rust with rustup. |

Run it again, or `wt install`, at any time: it rebuilds a tool only when its pin changed (`--force` rebuilds anyway). `wt update` pulls the latest wt and runs it. `wt doctor` shows what's installed and whether the current repository's filesystem can clone files.

To uninstall, delete the `wt` link (`~/.local/bin/wt` unless you chose another directory) and `~/.local/share/wt`.

## Set up a repository

In the main worktree, after installing and building once (new worktrees get only the ignored files that exist):

```sh
wt init                    # review the suggestion; .env entries copy secrets
wt init --write            # then commit .worktreeinclude
wt agents >> AGENTS.md     # tell the repository's agents to use wt
```

## Use

```sh
wt new feature-x           # prints the path: <repo>.worktrees/feature-x
cd ../your-repo.worktrees/feature-x
wt cargo build             # cargo gc build; plain cargo without cargo-gc
wt ls
wt rm feature-x            # refuses with changes; --force discards them
```

`wt new` takes a base as its second argument (default `HEAD`) and makes branch `wt/<name>`. `wt rm` deletes that branch only if it's merged. `WT_DIR` puts worktrees elsewhere. `wt doctor` shows what wt finds.

## Measured gains

Apple M5 Max, APFS, warm caches. Disk is space `df` reports used.

| Case | Plain git and cargo | wt |
|---|---|---|
| Next.js app, new worktree ready to build | 5.9 s, 493 MiB | 3.6 s, 39 MiB |
| ripgrep, new worktree built | 3.5 s, 287 MiB | 0.23 s, 1 MiB |
| ripgrep, 2 worktrees × 40 commits built | 1,219 MiB | 311 MiB (by hand, median of 3); 355 MiB (wt, 1 run) |

In the last case, git-coworktree alone used 969 MiB and cargo-gc alone 600 MiB. Times over the 40 commits were within noise for every setup. Runs varied by up to about ±250 MiB. Details, raw results and the scripts are in [`bench/`](bench/README.md).

## Tests

```sh
sh tests/test.sh           # needs wt installed with cargo-gc; 33 checks
```

## Limits

- Copy-on-write needs APFS, btrfs or XFS. Elsewhere, worktrees and `.worktreeinclude` entries cost their full size, and a cloned `target/` still saves the dependencies but not the worktree's own crates, which compile once because git checked their sources out anew. wt still works.
- `wt new` resets cargo-gc records only in `target/` directories inside the worktree, not in a `CARGO_TARGET_DIR` elsewhere.
- Measured on small projects and macOS only. CI runs the installer and the tests on Linux (ext4, without copy-on-write).
