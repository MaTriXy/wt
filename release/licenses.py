"""Collect the license texts of what a wt release package ships.

usage: licenses.py <src-dir> <go-modules.tsv> <cargo-metadata.json> <out-dir>

<src-dir> is third_party/, with git-coworktree and cargo-gc. <go-modules.tsv>
is `go list -deps` output for git-coworktree: path, version and directory of
each module. Built from vendor/, Go reports no directory; the module's files
are then in git-coworktree/vendor/<path>. <cargo-metadata.json> is `cargo metadata --filter-platform` for
cargo-gc; only crates reached through normal (not build or dev) dependencies
are linked into the binary, so only those are listed.

Writes <out-dir>/<tool or module>/<license files> and <out-dir>/README.md,
which lists each component with its version and declared license.
"""

import json
import os
import re
import shutil
import sys

LICENSE_FILE = re.compile(r"^(LICEN[CS]E|COPYING|NOTICE|PATENTS|UNLICENSE)", re.IGNORECASE)


def copy_licenses(src_dir, dst_dir):
    """Copy the license files at the top of src_dir; return their names."""
    names = sorted(n for n in os.listdir(src_dir)
                   if LICENSE_FILE.match(n) and os.path.isfile(os.path.join(src_dir, n)))
    if names:
        os.makedirs(dst_dir, exist_ok=True)
        for n in names:
            shutil.copyfile(os.path.join(src_dir, n), os.path.join(dst_dir, n))
    return names


def safe(name):
    return re.sub(r"[^A-Za-z0-9._-]", "_", name)


def main():
    src, go_tsv, cargo_json, out = sys.argv[1:5]
    os.makedirs(out, exist_ok=True)
    rows = []  # (component, version, license, files)

    for tool, license_id in (("git-coworktree", "Apache-2.0"), ("cargo-gc", "MIT")):
        files = copy_licenses(os.path.join(src, tool), os.path.join(out, tool))
        rows.append((tool, "pinned in pins.env", license_id, files))

    with open(go_tsv) as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) != 3 or not parts[1]:
                continue  # the main module has no version
            path, version, directory = parts
            if not directory:
                directory = os.path.join(src, "git-coworktree", "vendor", path)
            files = copy_licenses(directory, os.path.join(out, "go", safe(path)))
            rows.append((f"{path} (Go)", version, "see files", files))

    with open(cargo_json) as f:
        meta = json.load(f)
    packages = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    members = set(meta["workspace_members"])
    seen, todo = set(), list(members)
    while todo:
        pid = todo.pop()
        if pid in seen:
            continue
        seen.add(pid)
        for dep in nodes[pid]["deps"]:
            if any(k["kind"] is None for k in dep["dep_kinds"]):
                todo.append(dep["pkg"])
    for pid in sorted(seen - members, key=lambda i: (packages[i]["name"], packages[i]["version"])):
        p = packages[pid]
        directory = os.path.dirname(p["manifest_path"])
        dst = os.path.join(out, "rust", safe(f'{p["name"]}-{p["version"]}'))
        files = copy_licenses(directory, dst)
        if not files and p.get("license_file"):
            os.makedirs(dst, exist_ok=True)
            shutil.copyfile(os.path.join(directory, p["license_file"]),
                            os.path.join(dst, os.path.basename(p["license_file"])))
            files = [os.path.basename(p["license_file"])]
        rows.append((f'{p["name"]} (Rust)', p["version"], p.get("license") or "see files", files))

    with open(os.path.join(out, "README.md"), "w") as f:
        f.write("# Licenses\n\n")
        f.write("wt is MIT licensed (../LICENSE). This package also ships git-coworktree and "
                "cargo-gc, built from source, and the Go modules and Rust crates they link. "
                "Their license texts are in this directory.\n\n")
        f.write("| Component | Version | License | Files |\n|---|---|---|---|\n")
        for name, version, license_id, files in rows:
            f.write(f'| {name} | {version} | {license_id} | {", ".join(files) or "none in the package; see its declared license"} |\n')


if __name__ == "__main__":
    main()
