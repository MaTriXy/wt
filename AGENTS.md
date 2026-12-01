# AGENTS.md

Instructions for coding agents. Three tasks: install wt for a person, set up one of their repositories, and change wt itself. For what wt is and what it measured, see `README.md`.

To read this file without a clone: `curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/AGENTS.md`.

## Install wt for a person

No step prompts. Each command exits non-zero on failure, with a message that says what's wrong.

1. **Is wt there already?** Run `command -v wt`. If it prints a path, run `wt update`: a Homebrew install says to run `brew upgrade wt` instead, so run that. Then skip to step 6.
2. **Pick a method.** If `command -v brew` prints a path, use Homebrew (step 3). Otherwise, use the install script (step 4).
3. **Homebrew.** Run `brew install matrixy/tap/wt`. The packages are for macOS arm64 and x86_64 and Linux x86_64; elsewhere, use step 4. Both tools come built, so no Go or Rust is needed. Skip to step 6.
4. **Install script.** Run `command -v cargo`.
   - If cargo is missing and the person works on Rust projects, ask before you add `--with-rust`. It installs rustup and a stable toolchain, about 500 MB, in `$RUSTUP_HOME` and `$CARGO_HOME` (default `~/.rustup` and `~/.cargo`). Without Rust, wt works, but cargo-gc isn't built.
   - Then run:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/install.sh | sh
   # with Rust:
   curl -fsSL https://raw.githubusercontent.com/MaTriXy/wt/main/install.sh | sh -s -- --with-rust
   ```

   It clones wt into `$WT_HOME` (default `~/.local/share/wt`) and links `wt` into `$WT_BIN_DIR` or `--bin-dir` (default `~/.local/bin`). If go is missing or older than 1.27.4, it downloads Go from go.dev, checks the download's SHA-256, builds with it and deletes it. Expect 15 to 60 seconds.
5. **PATH.** If the output says `add to PATH`, run the `export` line it prints for this session. That line can name two directories, the bin directory and, after `--with-rust`, Cargo's. Ask before you add the line to the person's shell startup file; the installer never edits it.
6. **Check.** Run `wt doctor`. It should show a path for `git-coworktree`, and one for `cargo-gc` after a Homebrew install or when cargo is installed. Inside a repository it adds the `repository`, `worktrees in`, `copy-on-write` and `.worktreeinclude` lines. Outside one, their absence is normal.

If something fails:

| Output | What to do |
|---|---|
| `git X is too old` or `git is missing` | Tell the person the command the message names. It needs them, or sudo. |
| `rustc X is older than ...` | Run `rustup update`, then `wt install`. |
| `cc (a C linker) is missing` | Tell the person the command the message names. It needs sudo. |
| `... exists and isn't a link` | Something else named `wt` is in the bin directory. Ask the person, or pass `--bin-dir`. |
| `can't download` or a SHA-256 mismatch for Go | Retry once. If it persists, report it. Don't work around the check. |
| `this wt came from a release package` | It's a Homebrew install: `brew upgrade wt`. |

To uninstall: `brew uninstall wt`; or delete the `wt` link and `$WT_HOME`. Ask before you also remove Rust (`rustup self uninstall`) or a `PATH` line added to a startup file.

## Set up a repository

Do this once per repository, in its main worktree. Commit nothing without the person's agreement.

1. **Note the state.** Run `git status --short`, so you can tell the person what the next step changes.
2. **Install and build.** Run the project's usual install and build, such as `npm install` or `cargo build`. `wt new` copies the ignored files that `.worktreeinclude` lists at the time it runs, so they must exist in the main worktree. These commands can change tracked files, such as a lockfile, or add untracked ones, such as `Cargo.lock`. Run `git status --short` again and tell the person what changed. Leave those changes to them. New worktrees get neither tracked changes nor untracked files that aren't ignored.
3. **Suggest a `.worktreeinclude`.** Run `wt init`. It prints a suggestion with a comment and size for each entry, and changes nothing. Show it to the person. Point out each `.env` entry: it's a secret, and every new worktree gets a copy.
4. **Write it.** Run `wt init --write`, then delete the lines for the entries the person declined. If `.worktreeinclude` already exists, `--write` refuses. Then show `wt init | diff .worktreeinclude -` and add only the lines the person wants.
5. **Tell the repository's agents.** Run `wt agents`. It prints a `## Worktrees` section. If the repository has an `AGENTS.md` without that section, append it there. If it has only `CLAUDE.md`, append it there instead. If it has neither, create `AGENTS.md` with it.
6. **Try it.** Run `path=$(wt new wt-check)`. Only the path goes to stdout; git's progress goes to stderr. Check that each entry in `.worktreeinclude` exists under `$path`, then run `wt rm wt-check`.
7. **Commit** `.worktreeinclude` and the `AGENTS.md` or `CLAUDE.md` change, if the person agrees.

## Rules

- Never pass `--force` to `wt rm` unless the person said to discard that worktree's changes.
- Don't edit the person's shell startup files or `.worktreeinclude` without asking.
- Nothing goes upstream. Don't open issues or pull requests on git-coworktree or cargo-gc. Changes to wt go to `MaTriXy/wt`.

## Change wt itself

- The commands are POSIX `sh`. Run `shellcheck -x -S style install.sh bin/wt libexec/suggest-include.sh tests/test.sh bench/*.sh release/build.sh`. CI's shellcheck is older and stricter.
- Run `sh tests/test.sh` after a change. It needs wt installed with cargo-gc, and tests this clone's `bin/wt` unless `WT` names another.
- CI (`.github/workflows/`):
  - `test.yml` runs shellcheck, the installer and the tests on Linux.
  - `release.yml` builds the packages with `release/build.sh`. A tag `v<VERSION>` also publishes them and updates the Homebrew formula.
  - `brew.yml` installs from the tap and tests that install.
- To release: bump `VERSION`, commit, then tag `v<VERSION>` and push the tag.
- `pins.env` pins each tool to a reviewed commit. Change a pin only after reviewing the new commit. If its `go.mod` asks for a newer Go, update `GO_VERSION` and all four checksums from `https://go.dev/dl/?mode=json`.
- Patch neither tool. What wt adds lives in `bin/wt`, `install.sh`, `libexec/` and `release/`.
- If a change could affect the numbers, rerun the scripts in `bench/` and update `README.md`, `bench/README.md` and `docs/index.html`.
