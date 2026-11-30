# wt

Git worktrees for agents that cost little disk. `wt new` makes a worktree that shares disk blocks with the current one, places the ignored files that `.worktreeinclude` lists (dependencies, build caches, `.env`), and leaves Rust builds in it to `cargo-gc`, which removes what builds can no longer use.

It wraps two tools, built from source at reviewed commits (`pins.env`):

- [git-coworktree](https://github.com/dwisiswant0/git-coworktree): `git worktree add` with copy-on-write clones on APFS, btrfs and XFS.
- [cargo-gc](https://github.com/leostera/cargo-gc): removes outdated units and superseded object files from `target/`.

Neither is patched. What wt adds:

- `wt init`: suggests a `.worktreeinclude` from the project's stack (`libexec/suggest-include.sh`).
- `wt new` deletes the cargo-gc records that a cloned `target/` brings along. They name the source worktree's `Cargo.lock`, so cargo-gc in the new worktree keeps builds that only the source still uses; measured, the two tools together then do worse than cargo-gc alone.

## Setup

```sh
wt/bin/wt install          # needs go and cargo; builds into wt/tools/bin
export PATH="$PWD/wt/bin:$PATH"
cd your-repo
wt init                    # review the suggestion, then:
wt init --write            # and commit .worktreeinclude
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

For agents, in `AGENTS.md`:

```markdown
- Make worktrees with `wt new <name>` and remove them with `wt rm <name>`.
- Build Rust with `wt cargo <command>`, such as `wt cargo build` or `wt cargo test`.
```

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
sh wt/tests/test.sh        # needs wt install and cargo; 32 checks
```

## Limits

- Copy-on-write needs APFS, btrfs or XFS. Elsewhere, worktrees cost their full size; wt still works.
- `wt new` resets cargo-gc records only in `target/` directories inside the worktree, not in a `CARGO_TARGET_DIR` elsewhere.
- Measured on small projects and macOS only.
