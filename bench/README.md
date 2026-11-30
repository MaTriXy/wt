# Measurements

All runs: Apple M5 Max, APFS, macOS, git-coworktree at `0e6c023`, cargo-gc at `60c1b2a`, warm package and crate caches (which favors the setups without cloning). Disk is the free space `df` reports gone, because `du` counts a clone in full.

## One new worktree, ready to build

`new-worktree.sh` makes a worktree with `git coworktree add`, runs the install and build that make it usable, prints a TSV row and removes the worktree. Times are medians of 3 runs.

**Next.js 16.4.6 app from `create-next-app`, npm.** 466 MiB `node_modules/`, 23 MiB `.next/cache/`. Install is `npm install`, build is `npm run build`.

| `.worktreeinclude` | add | install | build | total | disk |
|---|---|---|---|---|---|
| none | 0.12 s | 2.42 s | 3.42 s | 5.94 s | 493 MiB |
| `/node_modules/` | 0.31 s | 0.28 s | 3.78 s | 4.36 s | 39 MiB |
| `wt init` suggestion (`node_modules/`, `.next/cache/`) | 0.31 s | 0.28 s | 3.00 s | 3.58 s | 39 MiB |

**ripgrep, Cargo.** 300 MiB debug `target/`. Build is `cargo build`.

| `.worktreeinclude` | add | build | crates compiled | total | disk |
|---|---|---|---|---|---|
| none | 0.13 s | 3.40 s | 38 | 3.54 s | 287 MiB |
| `wt init` suggestion (`/target/`) | 0.16 s | 0.06 s | 0 | 0.23 s | 1 MiB |

In a worktree with a cloned `target/`, an edit to `crates/core/main.rs` recompiled `ripgrep`, and the same edit in the source worktree recompiled nothing. Cargo's fingerprints name sources relative to the package, so the clone tracks the new worktree's files.

**Python, uv.** A cloned `.venv/` kept `VIRTUAL_ENV` and its scripts' interpreter pointing at the source worktree's `.venv/`, so `wt init` never suggests one. `uv sync` made a new one from its cache in 0.01 s.

## Two worktrees, 40 builds each

`many-builds.sh` makes 2 worktrees of ripgrep at tag `bench-base`, then in each checks out and builds every first-parent commit up to tag `bench-tip`: 40 commits, with a dependency update at commit 37. `cow` mode uses `git coworktree add` with `/target/` in `.worktreeinclude`; `native` uses `git worktree add`. The build is `cargo build` or `cargo gc build`. `POST_ADD` runs a command in each new worktree before the first build.

```sh
git -C ripgrep tag bench-base <commit>; git -C ripgrep tag bench-tip <commit 40 later>
POST_ADD='find target -name .cargo-gc -type d -prune -exec rm -rf {} +' \
  bench/many-builds.sh "$PWD/ripgrep" cow-gc-reset cow 'cargo gc build' 2
```

Medians of 3 runs (raw rows in `many-builds-results.tsv`):

| Setup | Disk | Crates compiled |
|---|---|---|
| `git worktree` + cargo | 1,219 MiB | 232 |
| git-coworktree + cargo | 969 MiB | 156 |
| `git worktree` + cargo-gc | 600 MiB | 232 |
| git-coworktree + cargo-gc, as is | 810 MiB | 156 |
| git-coworktree + cargo-gc, records deleted (what `wt new` does) | 311 MiB | 156 |
| git-coworktree + cargo-gc, records repointed to the new lockfile | 319 MiB | 156 |

Times were 50–97 s for every setup, within noise. Disk varied by up to about ±250 MiB between runs of one setup.

As is, the cloned `target/<profile>/.cargo-gc/state.json` names the source worktree's `Cargo.lock` by absolute path, so cargo-gc in the new worktree keeps builds that only the source still uses. Deleting the records works as well as repointing them and is simpler, so `wt new` deletes them.

One run with only `wt` commands (`wt new`, `wt cargo build`) used 355 MiB, and both final builds reported the expected version.

The "compiled" value 468 in some `cow-gc` rows of the TSV is a counting bug in an earlier version of the script, whose log glob also matched the `cow-gc-reset` and `cow-gc-repoint` logs; the true count is 156. Disk figures were unaffected. The script now matches only `log-<label>-<n>.txt`.
