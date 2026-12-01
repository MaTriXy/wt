"""Strip the code from vendored crates that no wt platform compiles.

usage: stub_crates.py <vendor-dir> <all.json> <target.json>...

<all.json> is `cargo metadata` for cargo-gc through its vendored sources, and
each <target.json> is the same with --filter-platform for one target that
release/build.sh builds. A crate that no target uses, such as windows-sys, must
stay in vendor/ because cargo resolves dependencies for every platform, but its
code is never compiled. This keeps its Cargo.toml and license files, replaces
its code with an empty src/lib.rs, and lists no files in .cargo-checksum.json,
so cargo checks none, while the package checksum still matches Cargo.lock.
"""

import json
import os
import re
import shutil
import sys

KEEP = re.compile(r"^(Cargo\.toml|LICEN[CS]E|COPYING|NOTICE|PATENTS|UNLICENSE)", re.IGNORECASE)
STUB = "// Not compiled on any platform wt ships; third_party/stub_crates.py removed the code.\n"


def node_ids(path):
    with open(path) as f:
        return {n["id"] for n in json.load(f)["resolve"]["nodes"]}


def main():
    vendor, all_json, targets = sys.argv[1], sys.argv[2], sys.argv[3:]
    with open(all_json) as f:
        packages = json.load(f)["packages"]
    used = set().union(*(node_ids(t) for t in targets))
    vendor = os.path.realpath(vendor)

    for p in sorted(packages, key=lambda p: p["name"]):
        directory = os.path.realpath(os.path.dirname(p["manifest_path"]))
        if p["id"] in used or os.path.dirname(directory) != vendor:
            continue
        with open(os.path.join(directory, ".cargo-checksum.json")) as f:
            checksum = json.load(f)
        for name in os.listdir(directory):
            if KEEP.match(name) and name != "Cargo.toml.orig":
                continue
            path = os.path.join(directory, name)
            if os.path.isdir(path) and not os.path.islink(path):
                shutil.rmtree(path)
            else:
                os.remove(path)
        os.makedirs(os.path.join(directory, "src"))
        with open(os.path.join(directory, "src", "lib.rs"), "w") as f:
            f.write(STUB)
        with open(os.path.join(directory, ".cargo-checksum.json"), "w") as f:
            json.dump({"files": {}, "package": checksum["package"]}, f)
        print(f"stubbed {os.path.basename(directory)}: used by no wt platform", file=sys.stderr)


if __name__ == "__main__":
    main()
