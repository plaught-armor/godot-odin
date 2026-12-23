#!/usr/bin/env python3
"""Checks that every library key of the committed .gdextension files names the precision.

The bindings lay out a Vector3 for the default single-precision engine. Without `single` in the key
a double-precision engine loads the library and crashes in it; with it, the engine refuses the file.

    tools/check_library_keys.py [ROOT]
"""
import pathlib
import subprocess
import sys


def bad_keys(path):
    """The library keys of one file that do not name `single`; a file with no key is bad too."""
    keys, inside = [], False
    for line in path.read_text().split("\n"):
        line = line.strip()
        if line.startswith("["):
            inside = line == "[libraries]"
        elif inside and "=" in line:
            keys.append(line.split("=")[0].strip())
    if not keys:
        return ["no library key"]
    return [k for k in keys if "single" not in k.split(".")]


def main():
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).parent.parent)
    # In a CI container the checkout has another owner, and git refuses it without `safe.directory`.
    git = ["git", "-c", "safe.directory=*", "-C", root]
    listed = subprocess.run(git + ["ls-files", "*.gdextension"], check=True, capture_output=True, text=True)
    files = listed.stdout.split("\n")[:-1]
    if not files:
        sys.exit("library keys: FAIL no .gdextension file in %s" % root)
    bad = ["%s: %s" % (f, k) for f in files for k in bad_keys(root / f)]
    if bad:
        sys.exit("library keys: FAIL without `single`:\n  " + "\n  ".join(bad))
    print("library keys: PASS %d files" % len(files))


main()
