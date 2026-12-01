# AGENTS.md

Instructions for coding agents. Three tasks: install wt for a person, set up one of their repositories, and change wt itself. For what wt is and what it measured, see `README.md`.

To read this file without a clone: `gh api repos/MaTriXy/wt/contents/AGENTS.md -H 'Accept: application/vnd.github.raw'`.

## Install wt for a person

Every step runs without prompts. On failure, the installer exits non-zero with a line that starts `wt install: error:` and says what's wrong.

1. **Is it installed?** Run `command -v wt && wt doctor`. If it is, run `wt update` and go to step 6.
2. **GitHub access.** The repository is private. Run `gh auth status`. If they aren't signed in, ask the person to run `gh auth login` themselves, because it's interactive, or to add an SSH key to GitHub. If the clone still fails, they need access to `MaTriXy/wt`.
3. **Rust.** Run `command -v cargo`. If cargo is there, nothing to decide. If it isn't and the person works on Rust projects, ask before you add `--with-rust`. It installs rustup and a stable toolchain, about 500 MB, in `~/.rustup` and `~/.cargo`. Without Rust, wt works, but cargo-gc isn't built.
4. **Install.** This clones into `~/.local/share/wt`, builds into it and links `~/.local/bin/wt`:

   ```sh
   gh api repos/MaTriXy/wt/contents/install.sh -H 'Accept: application/vnd.github.raw' | sh
   # with Rust:
   gh api repos/MaTriXy/wt/contents/install.sh -H 'Accept: application/vnd.github.raw' | sh -s -- --with-rust
   ```

   `WT_HOME` and `WT_BIN_DIR` (or `--bin-dir`) choose other directories. Later installs remember the bin directory. It takes 15 to 60 seconds, most of it building.
5. **PATH.** If the output has `add to PATH`, run the `export` line it prints for this session. Ask before you add that line to the person's shell startup file; the installer never edits it.
6. **Check.** Run `wt doctor`. A good install shows a path for `git-coworktree`, a path for `cargo-gc` if cargo is installed, and, inside a repository on APFS, btrfs or XFS, `copy-on-write: yes`.

If something fails:

| Output | What to do |
|---|---|
| `git X is too old` or `git is missing` | Tell the person the command the message names. It needs them, or sudo. |
| `can't clone MaTriXy/wt` | Step 2. |
| `rustc X is older than ...` | Run `rustup update`, then `wt install`. |
| `cc (a C linker) is missing` | Tell the person the command the message names. It needs sudo. |
| `... exists and isn't a link` | Something else is named `wt` in the bin directory. Ask the person, or pass `--bin-dir`. |
| `can't download` or a SHA-256 mismatch | Retry once. If it persists, report it; don't work around the check. |

To uninstall: delete the `wt` link in the bin directory and `~/.local/share/wt`.

## Set up a repository

Do this once per repository, in its main worktree, with the person's agreement before you commit anything.

1. **Install and build first.** Run the project's install and build, such as `npm install` or `cargo build`. New worktrees get only the ignored files that exist now.
2. **Suggest a `.worktreeinclude`.** Run `wt init`, read the suggestion and show it to the person. Point out every `.env` entry: it's a secret, and every new worktree gets a copy. Drop what they don't want.
3. **Write it.** `wt init --write` refuses if the file exists. Then compare the suggestion with the file and edit the file by hand.
4. **Tell the repository's agents.** Run `wt agents`. It prints a section for the repository's `AGENTS.md` (or `CLAUDE.md`). Add it, unless the file already has a section that mentions `wt new`.
5. **Try it.** Run `wt new wt-check`. The last line printed is the new worktree's path. Check that the listed files are there, then run `wt rm wt-check`.
6. **Commit** `.worktreeinclude` and the `AGENTS.md` change, if the person agrees.

## Rules

- Never pass `--force` to `wt rm` unless the person said to discard that worktree's changes.
- Don't edit the person's shell startup files or `.worktreeinclude` without asking.
- Nothing goes upstream. Don't open issues or pull requests on git-coworktree, cargo-gc or their forks. Changes go to `MaTriXy/wt`.

## Change wt itself

- Everything is POSIX `sh`. Run `shellcheck -x -S style install.sh bin/wt libexec/suggest-include.sh tests/test.sh bench/*.sh`; CI's shellcheck is older and stricter.
- Run `sh tests/test.sh` after a change. It needs wt installed with cargo-gc. CI runs shellcheck, the installer and the tests on Linux (`.github/workflows/test.yml`).
- `pins.env` pins each tool to a reviewed commit. Change a pin only after reviewing the new commit. If its `go.mod` asks for a newer Go, update `GO_VERSION` and all four checksums from `https://go.dev/dl/?mode=json`.
- Patch neither tool. What wt adds lives in `bin/wt`, `install.sh` and `libexec/`.
- If a change could affect the numbers, rerun the scripts in `bench/` and update `README.md` and `bench/README.md`.
