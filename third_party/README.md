# third_party

The sources wt builds its two tools from, so that a build needs nothing from the network but a Go and a Rust toolchain.

| Directory | Upstream | License |
|---|---|---|
| `git-coworktree/` | [dwisiswant0/git-coworktree](https://github.com/dwisiswant0/git-coworktree) | Apache-2.0 |
| `cargo-gc/` | [leostera/cargo-gc](https://github.com/leostera/cargo-gc) | MIT |

Each directory is its repository's tree at the commit [`pins.env`](../pins.env) names, unpatched, plus `vendor/`: the Go modules (`go mod vendor`) or Rust crates (`cargo vendor`) it depends on, each with its own license. Three crates that none of wt's platforms compile, `windows-sys`, `windows-link` and `r-efi`, keep only their `Cargo.toml` and licenses; cargo needs them to resolve the lock file. See [`stub_crates.py`](stub_crates.py).

To move to another upstream commit: review it, change its pin in `pins.env`, run `sh third_party/vendor.sh`, review `git diff --stat third_party`, and commit with `git add -f third_party`. CI runs `vendor.sh` on every push and fails if it changes anything, so the directories always match their pins.

Builds use these directories only through `install.sh --from-source` and `release/build.sh`:

```sh
cd third_party/git-coworktree && GOFLAGS=-mod=vendor go build .
cd third_party/cargo-gc && cargo build --release --offline \
  --config 'source.crates-io.replace-with="vendored-sources"' \
  --config 'source.vendored-sources.directory="vendor"'
```
