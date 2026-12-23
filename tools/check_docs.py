#!/usr/bin/env python3
"""Checks every Odin block of README.md and docs/ with `odin check -vet`.

    tools/check_docs.py CODECGEN

CODECGEN is the built tools/codecgen. The packages in tools/doccheck/ hold what the pages leave
out: the imports, and the names a block takes from the game around it. In them a line

    //@ docs/api/core.md 2 all

is replaced with that page's second Odin block. `decls` in place of `all` takes only the block's
paragraphs that declare something at file scope, and `body` only the others, the statements, which
belong inside a proc. A block that no package takes, whole or in both its halves, fails: a new
block in a page needs its line here. Needs odin on PATH; no engine.
"""
import pathlib
import re
import shutil
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
BLOCK = re.compile(r"^```odin\n(.*?)^```", re.M | re.S)
MARK = re.compile(r"^//@ (\S+) (\d+) (all|decls|body)$", re.M)
# A paragraph that declares something at file scope: after its comments, an attribute or `name ::`.
DECL = re.compile(r"(?:[ \t]*//[^\n]*\n)*(?:@|\w+[ \t]*::)")


def blocks() -> dict[tuple[str, int], str]:
    pages = [REPO / "README.md", *sorted((REPO / "docs").rglob("*.md"))]
    return {
        (page.relative_to(REPO).as_posix(), i): block
        for page in pages
        for i, block in enumerate(BLOCK.findall(page.read_text()), 1)
    }


def part(block: str, kind: str) -> str:
    # The pages import the bindings from where a game keeps them.
    block = re.sub(r'"\.\./(?:godot-odin|addons/godot_odin)/', '"repo:', block)
    if kind == "all":
        return block
    keep = kind == "decls"
    return "\n\n".join(p for p in re.split(r"\n(?=\n\S)", block) if bool(DECL.match(p.lstrip("\n"))) == keep)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    codecgen = pathlib.Path(sys.argv[1]).resolve()
    found = blocks()
    taken: dict[tuple[str, int], set[str]] = {key: set() for key in found}

    def fill(m: re.Match) -> str:
        key = (m[1], int(m[2]))
        if key not in found:
            sys.exit(f"docs blocks: FAIL tools/doccheck asks for {m[1]} block {m[2]}, which is not there")
        text = part(found[key], m[3])
        if not text.strip():
            sys.exit(f"docs blocks: FAIL {m[1]} block {m[2]} has no {m[3]}")
        taken[key].add(m[3])
        return text

    out = REPO / "tmp" / "check-docs"
    shutil.rmtree(out, ignore_errors=True)
    shutil.copytree(REPO / "tools" / "doccheck", out)
    for path in sorted(out.rglob("*.odin")):
        path.write_text(MARK.sub(fill, path.read_text()))
    for (page, i), kinds in taken.items():
        whole = "all" in kinds or all(k in kinds or not part(found[page, i], k).strip() for k in ("decls", "body"))
        if not whole:
            print(f"docs blocks: FAIL {page} block {i} is not checked: give it a line in tools/doccheck")
            return 1

    # The codec the netsync page generates, with the flags it shows and its message type.
    gen = subprocess.run(
        [codecgen, out / "game", "--out", out / "game" / "gen_codec.odin", "--package", "game",
         "--prefix", "game_", "--state", "Unit", "--input", "Move", "--message", "Net_Chat"],
        capture_output=True, text=True)
    if gen.returncode != 0:
        print(gen.stdout + gen.stderr + "docs blocks: FAIL codecgen refuses the netsync page's structs")
        return 1

    failed = False
    for package in sorted(p for p in out.iterdir() if p.is_dir()):
        check = subprocess.run(
            ["odin", "check", package, "-no-entry-point", "-vet", f"-collection:repo={REPO}", f"-collection:wire={REPO / 'wire'}"],
            capture_output=True, text=True)
        if check.returncode != 0 or check.stderr.strip():
            print(check.stdout + check.stderr, end="")
            failed = True
    if failed:
        print("docs blocks: FAIL, filled in under tmp/check-docs/")
        return 1
    shutil.rmtree(out)
    print(f"docs blocks: PASS {len(found)} blocks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
