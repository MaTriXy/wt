# AGENTS.md

Instructions for coding agents. Three tasks: install wt for a person, set up one of their repositories, and change wt itself. For what wt is and what it measured, see `README.md`.

To read this file without a clone: `curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/AGENTS.md`.

## Install wt for a person

No step prompts. Each command exits non-zero on failure, with a message that says what's wrong.

1. **Is wt there already?** Run `command -v wt`. If it prints a path, run `wt update`: a Homebrew install says to run `brew upgrade wt` instead, so run that. Then skip to step 5.
2. **Pick a method.** If `command -v brew` prints a path, use Homebrew (step 3). Otherwise, use the install script (step 4). Both install release packages with git-coworktree and cargo-gc prebuilt, for macOS arm64 and x86_64 and Linux x86_64 and arm64: no Go, Rust or compiler is needed.
3. **Homebrew.** Run `brew install matrixy/tap/wt`. Skip to step 5.
4. **Install script.** Run:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/install.sh | sh
   ```

   It downloads the latest release's package for this platform, checks its SHA-256 and, if `gh` is signed in, its build provenance, unpacks it into `$WT_HOME` (default `~/.local/share/wt`) and links `wt` into `$WT_BIN_DIR` or `--bin-dir` (default `~/.local/bin`). It takes seconds. If the output says `add to PATH`, run the `export` line it prints for this session. Ask before you add that line to the person's shell startup file; the installer never edits it.
5. **Check.** Run `wt doctor`. It should show a path for `git-coworktree` and for `cargo-gc`. Inside a repository it adds the `repository`, `worktrees in`, `copy-on-write` and `.worktreeinclude` lines. Outside one, their absence is normal.

Build from source only if the person asks: `… | sh -s -- --from-source`. It clones wt and builds both tools from `third_party/`, which needs Go (downloaded and checked if missing) and, for cargo-gc, Rust and a C linker. Ask before adding `--with-rust`, which installs rustup and a stable toolchain, about 500 MB, in `~/.rustup` and `~/.cargo`.

If something fails:

| Output | What to do |
|---|---|
| `git X is too old` or `git is missing` | Tell the person the command the message names. It needs them, or sudo. |
| `... exists and isn't a link` | Something else named `wt` is in the bin directory. Ask the person, or pass `--bin-dir`. |
| `... exists and isn't a wt install` | Something else is in `$WT_HOME`. Ask the person, or set `WT_HOME`. |
| `can't download`, `can't reach` or a SHA-256 mismatch | Retry once. If it persists, report it. Don't work around the check. |
| `has no valid build provenance` | Stop and report it: the package may not be what the release workflow built. Don't retry another way. |
| `this wt came from a release package` | It's a Homebrew install: `brew upgrade wt`. |
| From source: `rustc X is older than ...` | Run `rustup update`, then `wt install`. |
| From source: `cc (a C linker) is missing` | Tell the person the command the message names. It needs sudo. |

To uninstall: `brew uninstall wt`; or delete the `wt` link and `$WT_HOME`. Ask before you also remove Rust (`rustup self uninstall`) or a `PATH` line added to a startup file.

## Set up a repository

Do this once per repository, in its main worktree. Commit nothing without the person's agreement.

1. **Note the state.** Run `git status --short`, so you can tell the person what the next step changes.
2. **Install and build.** Run the project's usual install and build, such as `npm install` or `cargo build`. `wt new` copies the ignored files that `.worktreeinclude` lists at the time it runs, so they must exist in the main worktree. These commands can change tracked files, such as a lockfile, or add untracked ones, such as `Cargo.lock`. Run `git status --short` again and tell the person what changed. Leave those changes to them. New worktrees get neither tracked changes nor untracked files that aren't ignored.
3. **Suggest a `.worktreeinclude`.** Run `wt init`. It prints a suggestion with a comment and size for each entry, and changes nothing. Show it to the person. `.env` files appear only in a comment: they hold secrets. Ask the person whether every new worktree should get a copy.
4. **Write it.** Run `wt init --write`, adding `--with-env` only if the person wants the `.env` files copied, then delete the lines for the entries the person declined. If `.worktreeinclude` already exists, `--write` refuses. Then show `wt init | diff .worktreeinclude -` and add only the lines the person wants.
5. **Tell the repository's agents.** Run `wt agents`. It prints a `## Worktrees` section. If the repository has an `AGENTS.md` without that section, append it there. If it has only `CLAUDE.md`, append it there instead. If it has neither, create `AGENTS.md` with it.
6. **Try it.** Run `path=$(wt new wt-check)`. Only the path goes to stdout; git's progress goes to stderr. Check that each entry in `.worktreeinclude` exists under `$path`, then run `wt rm wt-check`.
7. **Commit** `.worktreeinclude` and the `AGENTS.md` or `CLAUDE.md` change, if the person agrees.

## Rules

- Never pass `--force` to `wt rm` unless the person said to discard that worktree's changes.
- Don't edit the person's shell startup files or `.worktreeinclude` without asking.
- Nothing goes upstream. Don't open issues or pull requests on git-coworktree or cargo-gc. Changes to wt go to `MaTriXy/wt`.

## Change wt itself

- The commands are POSIX `sh`. Run `shellcheck -x -S style install.sh bin/wt libexec/suggest-include.sh tests/test.sh bench/*.sh release/build.sh third_party/vendor.sh`. CI's shellcheck is older and stricter.
- In a clone, `sh install.sh` builds the tools from `third_party/` into `tools/bin`. Run `sh tests/test.sh` after a change. It needs wt installed with cargo-gc, and tests this clone's `bin/wt` unless `WT` names another.
- CI (`.github/workflows/`):
  - `test.yml` runs shellcheck, checks that `third_party/` is what `third_party/vendor.sh` makes from `pins.env`, and builds from source and runs the tests on Linux and macOS.
  - `release.yml` builds each package with `release/build.sh` on its own platform and runs the tests against it. A tag `v<VERSION>` also publishes them with build provenance and updates the Homebrew formula.
  - `released.yml` installs the latest release with Homebrew and with the install script, and tests both. Run it after a release.
- To release: bump `VERSION`, commit, then tag `v<VERSION>` and push the tag. Without the `HOMEBREW_TAP_TOKEN` secret, update `Formula/wt.rb` in MaTriXy/homebrew-tap by hand: the version and the four sha256 lines from `checksums.txt`, in the formula's order: darwin-arm64, darwin-amd64, linux-amd64, linux-arm64.
- `third_party/` holds both tools at their pins in `pins.env`, with their dependencies. Change a pin only after reviewing the new commit, then run `sh third_party/vendor.sh` (it needs go, cargo and the network) and commit with `git add -f third_party`. If the new `go.mod` asks for a newer Go, update `GO_VERSION` and all four checksums from `https://go.dev/dl/?mode=json`.
- Patch neither tool, and never edit `third_party/` by hand. What wt adds lives in `bin/wt`, `install.sh`, `libexec/` and `release/`.
- If a change could affect the numbers, rerun the scripts in `bench/` and update `README.md`, `bench/README.md` and `docs/index.html`.
