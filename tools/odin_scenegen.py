#!/usr/bin/env python3
"""Generate build-time checked node paths from a Godot project's .tscn scenes.

For each scene it writes gen_scene_<stem>.odin into an Odin package: one Scene_Path constant per
node, typed with the node's class, so `godot.get_node(root, player_body_sprite)` returns a
godot.Sprite2D and a mistyped path is a name the Odin build cannot find.

    tools/odin_scenegen.py --package NAME --classes SRC_DIR [--import PATH] PROJECT_DIR OUT_DIR

PROJECT_DIR is the folder holding project.godot. Every .tscn under it is read, except those in
addons/ and in the folders Godot skips: hidden ones, ones with a .gdignore, other projects. OUT_DIR is the package to write into, usually SRC_DIR. The generated file
imports package godot by its path relative to OUT_DIR, or by PATH when --import gives one (to
write a copy somewhere else, as example/build.sh does to check the committed files). SRC_DIR is scanned for
`godot.class(Struct, "Name", ...)`: a node whose type= is such an extension class gets type ^Struct.
Any gen_scene_*.odin in OUT_DIR that no scene wrote is removed.

Constants are named <stem>_<path>, snake case: Body/Sprite in player.tscn is player_body_sprite,
the root is player_root. A node with unique_name_in_owner is reached as %Name, named
<stem>_<name>, and the nodes below it by %Name/Child. An instanced scene's node takes the class
of that scene's root; the nodes inside it are not listed here: use that scene's own constants
from its root. An inherited scene (a root with instance= and no type=) takes its base scene's
nodes and its root's class, then adds its own. An imported model (.glb, .gltf, .blend, .fbx) is a
scene of which only the root is known, with the class its .import file names.

It fails, naming the scene and node, on anything it would otherwise have to guess: an unknown
section or escape, an instance it cannot read (a binary .scn, a placeholder), a class it cannot map, a duplicate node, two names that mangle to
the same constant, two scenes with the same stem.
"""
import argparse
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
GODOT = ROOT / "godot"

ODIN_KEYWORDS = set(
    "map proc struct union enum bit_set bit_field dynamic distinct in not_in cast transmute"
    " auto_cast context defer return import package foreign when where if else for switch case"
    " fallthrough break continue or_else or_return or_break or_continue using matrix typeid nil"
    .split()
)

SECTIONS = {"gd_scene", "ext_resource", "sub_resource", "node", "connection", "editable"}

# What String.c_escape writes in a scene, by the letter after the backslash.
ESCAPES = {
    "a": "\a", "b": "\b", "f": "\f", "n": "\n", "r": "\r", "t": "\t", "v": "\v",
    "'": "'", '"': '"', "\\": "\\",
}

# Odin builds x_windows.odin for Windows only: the last words of a file name it takes that way.
ODIN_TARGETS = set(
    "windows darwin linux essence freebsd openbsd netbsd haiku wasi js orca freestanding"
    " amd64 i386 arm32 arm64 wasm32 wasm64p32 riscv64".split()
)


class Fail(Exception):
    pass


def engine_classes():
    text = (GODOT / "gen_types.odin").read_text(encoding="utf-8")
    return set(re.findall(r"^(\w+) :: distinct rawptr$", text, re.M))


def extension_classes(src):
    """Godot class name -> Odin struct, from every godot.class call under `src`."""
    out = {}
    for f in sorted(pathlib.Path(src).rglob("*.odin")):
        for struct, name in re.findall(r'godot\.class\(\s*(\w+)\s*,\s*"([^"\\]+)"', f.read_text(encoding="utf-8")):
            if name in out and out[name] != struct:
                raise Fail(f"{f}: class {name} registered as both {out[name]} and {struct}")
            out[name] = struct
    return out


def read_string(text, i, where):
    """The quoted string starting at text[i], and the index past it."""
    assert text[i] == '"'
    out = []
    i += 1
    while i < len(text):
        c = text[i]
        if c == '"':
            return "".join(out), i + 1
        if c == "\\":
            e = text[i + 1 : i + 2]
            if e not in ESCAPES:
                raise Fail(f"{where}: escape \\{e} in a string")
            out.append(ESCAPES[e])
            i += 2
            continue
        out.append(c)
        i += 1
    raise Fail(f"{where}: unterminated string")


def read_value(text, i, stops, where):
    """The index past the value starting at text[i]: the first of `stops` outside its strings and
    brackets, or the end of the text."""
    depth = 0
    while i < len(text):
        c = text[i]
        if c == '"':
            _, i = read_string(text, i, where)
            continue
        if depth == 0 and c in stops:
            return i
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
            if depth < 0:
                raise Fail(f"{where}: unbalanced brackets")
        i += 1
    if depth != 0:
        raise Fail(f"{where}: unbalanced brackets")
    return i


def sections(path):
    """The scene's sections in order: (kind, attrs, props, line). Props are the raw values of a
    section's `key = value` lines; a value may span lines, through brackets and strings."""
    text = path.read_text(encoding="utf-8")
    out = []
    i = 0
    while i < len(text):
        c = text[i]
        if c in " \t\r\n":
            i += 1
            continue
        line = text.count("\n", 0, i) + 1
        where = f"{path}:{line}"
        if c == ";":
            raise Fail(f"{where}: a comment line")
        if c == "[":
            m = re.compile(r"\[(\w+)").match(text, i)
            if not m or m.group(1) not in SECTIONS:
                raise Fail(f"{where}: unknown section {text[i:].splitlines()[0]!r}")
            attrs, i = read_attrs(text, m.end(), where)
            out.append((m.group(1), attrs, {}, line))
            continue
        m = re.compile(r'("(?:[^"\\]|\\.)*"|[^\s="\[\];]+)\s*=\s*').match(text, i)
        if not m or not out:
            raise Fail(f"{where}: a line that is neither a section nor a property")
        i = read_value(text, m.end(), "\n", where)
        out[-1][2][m.group(1)] = text[m.end() : i].strip()
    return out


def read_attrs(text, i, where):
    """The attributes of a section header from text[i], and the index past its closing bracket. A
    string is its text, ExtResource("id") is ("ext", id), and anything else is left as written:
    the engine adds attributes, and only the ones read here have to be understood."""
    attrs = {}
    while i < len(text):
        if text[i] in " \t\r\n":
            i += 1
            continue
        if text[i] == "]":
            return attrs, i + 1
        m = re.compile(r"(\w+)\s*=\s*").match(text, i)
        if not m:
            raise Fail(f"{where}: cannot read section attributes {text[i:].splitlines()[0]!r}")
        key = m.group(1)
        if key in attrs:
            raise Fail(f"{where}: attribute {key} twice")
        i = m.end()
        if text[i : i + 1] == '"':
            attrs[key], i = read_string(text, i, where)
            continue
        end = read_value(text, i, " \t\r\n]", where)
        ext = re.fullmatch(r'ExtResource\(\s*"([^"\\]*)"\s*\)', text[i:end])
        attrs[key] = ("ext", ext.group(1)) if ext else text[i:end]
        i = end
    raise Fail(f"{where}: a section without its closing bracket")


class Scene:
    def __init__(self, path, res, project):
        self.path, self.res, self.project = path, res, project
        # Node path from the root ("." for the root) -> (class, unique, line).
        self.nodes = {}
        self.order = []
        # The nodes that are instances of another scene.
        self.instanced = set()

    def inside_instance(self, node):
        """Whether `node` is an instanced scene or a node below one."""
        return any(p in (".", node) or node.startswith(p + "/") for p in self.instanced)


class Project:
    def __init__(self, root, engine, extension):
        self.root, self.engine, self.extension = root, engine, extension
        self.scenes = {}
        self.busy = set()

    def res_of(self, path):
        return "res://" + path.relative_to(self.root).as_posix()

    def file_of(self, res, where):
        if not res.startswith("res://"):
            raise Fail(f"{where}: scene path {res!r} is not res://")
        f = self.root / res[len("res://") :]
        if not f.is_file():
            raise Fail(f"{where}: no scene {res}")
        return f

    def scene(self, path):
        path = path.resolve()
        if path in self.scenes:
            return self.scenes[path]
        if path in self.busy:
            raise Fail(f"{path}: instances itself")
        self.busy.add(path)
        s = load(self, path) if path.suffix == ".tscn" else load_model(self, path)
        self.busy.discard(path)
        self.scenes[path] = s
        return s


def load_model(project, path):
    """An imported model as a scene of one node, its root."""
    if path.suffix == ".scn":
        raise Fail(f"{path}: a binary scene cannot be read; save it as .tscn")
    settings = path.with_name(path.name + ".import")
    if not settings.is_file():
        raise Fail(f"{path}: not imported; open the project in the editor once")
    options = dict(re.findall(r'^(importer|nodes/root_type)="(.*)"$', settings.read_text(encoding="utf-8"), re.M))
    if options.get("importer") != "scene":
        raise Fail(f"{path}: made by importer {options.get('importer')}, whose root class is not known")
    root = options.get("nodes/root_type") or "Node3D"
    if root not in project.engine and root not in project.extension:
        # A script's class: its engine base is not written here, and Node holds for any.
        root = "Node"
    s = Scene(path, project.res_of(path), project)
    s.nodes["."] = (root, False, 1)
    s.order.append(".")
    s.instanced.add(".")
    return s


def load(project, path):
    s = Scene(path, project.res_of(path), project)
    secs = sections(path)
    if not secs or secs[0][0] != "gd_scene":
        raise Fail(f"{path}: does not start with [gd_scene]")
    fmt = secs[0][1].get("format")
    if fmt not in ("3", "4"):
        raise Fail(f"{path}: scene format {fmt}, not 3 or 4")
    ext = {}
    for kind, attrs, props, line in secs[1:]:
        where = f"{path}:{line}"
        if kind == "ext_resource":
            if "id" not in attrs or "path" not in attrs:
                raise Fail(f"{where}: ext_resource without id or path")
            ext[attrs["id"]] = (attrs.get("type"), attrs["path"])
            continue
        if kind != "node":
            continue
        if "instance_placeholder" in attrs:
            raise Fail(f"{where}: instance placeholders are not supported")
        name = attrs.get("name")
        if not name or "/" in name or name.startswith("%") or name in (".", ".."):
            raise Fail(f"{where}: node name {name!r}")
        unique = props.get("unique_name_in_owner")
        if unique not in (None, "true", "false"):
            raise Fail(f"{where}: unique_name_in_owner = {unique}")
        cls = attrs.get("type")
        sub = None
        if "instance" in attrs:
            ref = attrs["instance"]
            if not isinstance(ref, tuple) or ref[1] not in ext:
                raise Fail(f"{where}: instance is not a known ExtResource")
            kind_of, res = ext[ref[1]]
            if kind_of != "PackedScene":
                raise Fail(f"{where}: instance of a {kind_of}, not a PackedScene")
            sub = project.scene(project.file_of(res, where))
        if "parent" not in attrs:
            if s.nodes:
                raise Fail(f"{where}: a second root")
            if sub is not None and cls is None:
                # An inherited scene: the base scene's nodes, then this file's.
                for p in sub.order:
                    s.nodes[p] = sub.nodes[p]
                    s.order.append(p)
                s.instanced |= sub.instanced
                if unique == "true":
                    raise Fail(f"{where}: a unique root")
                continue
            if sub is not None:
                raise Fail(f"{where}: a root with both type= and instance=")
            if cls is None:
                raise Fail(f"{where}: a root without type=")
            s.nodes["."] = (cls, False, line)
            s.order.append(".")
            continue
        parent = attrs["parent"]
        if not s.nodes:
            raise Fail(f"{where}: a node before the root")
        node = name if parent == "." else f"{parent}/{name}"
        if parent != "." and parent not in s.nodes:
            if s.inside_instance(parent):
                # Inside an instanced scene, which lists its own nodes.
                continue
            raise Fail(f"{where}: parent {parent!r} is not a node of the scene")
        if sub is not None and cls is not None:
            raise Fail(f"{where}: a node with both type= and instance=")
        if sub is not None:
            cls = sub.nodes["."][0]
        if cls is None:
            if node in s.nodes:
                # An override of a node the base scene has; it may make the node unique, or not.
                c, u, l = s.nodes[node]
                s.nodes[node] = (c, u if unique is None else unique == "true", l)
                continue
            # An override of a node inside an instanced scene, which lists its own nodes.
            if s.inside_instance(parent):
                continue
            raise Fail(f"{where}: node {node} has no type= and is in no scene it inherits")
        if node in s.nodes:
            raise Fail(f"{where}: node {node} twice")
        s.nodes[node] = (cls, unique == "true", line)
        s.order.append(node)
        if sub is not None:
            s.instanced.add(node)
    return s


def snake(segment):
    t = re.sub(r"([a-z])([A-Z])", r"\1_\2", segment)
    t = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1_\2", t)
    # Letters and decimal digits of any script: what an Odin name may hold.
    t = "".join(c if c.isalpha() or c.isdecimal() else "_" for c in t.lower())
    return re.sub(r"_+", "_", t).strip("_")


def odin_type(project, cls, where):
    if cls in project.extension:
        return "^" + project.extension[cls]
    if cls in project.engine:
        return "godot." + cls
    raise Fail(f"{where}: class {cls} is neither an engine class nor a godot.class in the sources")


def constants(project, s, stem, seen):
    """(name, odin type, path text) per node, in scene order. `seen` maps each constant name made
    so far, in any scene, to where it came from."""
    out = []
    prefix = stem if not stem[0].isdigit() else "scene_" + stem
    for node in s.order:
        cls, unique, line = s.nodes[node]
        where = f"{s.path}:{line}"
        if node == ".":
            text, parts = ".", ["root"]
        else:
            segs = node.split("/")
            # The nearest unique ancestor (or the node itself) starts the path as %Name.
            text, parts = node, segs
            for k in range(len(segs), 0, -1):
                anc = "/".join(segs[:k])
                if s.nodes.get(anc, (None, False))[1]:
                    text = "/".join(["%" + segs[k - 1]] + segs[k:])
                    parts = segs[k - 1 :]
                    break
        mangled = [snake(p) for p in parts]
        if any(m == "" for m in mangled):
            raise Fail(f"{where}: node {node} has a name with no letters or digits")
        name = "_".join([prefix] + mangled)
        if name in ODIN_KEYWORDS:
            name += "_"
        if name in seen:
            raise Fail(f"{where}: node {node} and {seen[name]} both make the constant {name}")
        seen[name] = f"node {node} of {s.res}"
        out.append((name, odin_type(project, cls, where), text))
    return out


def odin_string(t):
    back = {c: "\\" + letter for letter, c in ESCAPES.items() if c != "'"}
    return '"' + "".join(back.get(c, c) for c in t) + '"'


def scene_files(root):
    """Every .tscn Godot's file system lists under `root`, without addons/."""
    out = []
    for folder, below, names in os.walk(root):
        here = pathlib.Path(folder)
        if here != root and any((here / f).exists() for f in (".gdignore", "project.godot")):
            below.clear()
            continue
        below[:] = [d for d in below if not d.startswith(".") and not (here == root and d == "addons")]
        out += [here / n for n in names if n.endswith(".tscn") and not n.startswith(".")]
    return sorted(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--package", required=True)
    ap.add_argument("--classes", required=True)
    ap.add_argument("--import", dest="godot_import")
    ap.add_argument("project")
    ap.add_argument("out")
    a = ap.parse_args()
    root = pathlib.Path(a.project).resolve()
    out = pathlib.Path(a.out).resolve()
    if not (root / "project.godot").is_file():
        raise Fail(f"{root}: no project.godot")
    project = Project(root, engine_classes(), extension_classes(a.classes))
    files = scene_files(root)
    stems = {}
    for f in files:
        stem = snake(f.stem)
        if not stem:
            raise Fail(f"{f}: a scene name with no letters or digits")
        if stem in stems:
            raise Fail(f"scenes {stems[stem]} and {f} both make the prefix {stem}")
        stems[stem] = f
    godot_import = a.godot_import or os.path.relpath(GODOT, out).replace(os.sep, "/")
    written = set()
    seen = {}
    for stem, f in stems.items():
        s = project.scene(f)
        rows = constants(project, s, stem, seen)
        width = max(len(r[0]) for r in rows)
        lines = [
            f"// Generated by tools/odin_scenegen.py from {s.res}. Do not edit.",
            f"package {a.package}",
            "",
            f'import "{godot_import}"',
            "",
        ]
        for name, typ, text in rows:
            lines.append(f"{name:<{width}} :: godot.Scene_Path({typ}, {odin_string(s.res)}, {odin_string(text)}){{}}")
        # A last word Odin reads as a system would keep the file out of every other build.
        clash = "_" if stem.rsplit("_", 1)[-1] in ODIN_TARGETS else ""
        target = out / f"gen_scene_{stem}{clash}.odin"
        target.write_text("\n".join(lines) + "\n", encoding="utf-8")
        written.add(target.name)
    for old in out.glob("gen_scene_*.odin"):
        if old.name not in written:
            old.unlink()


if __name__ == "__main__":
    try:
        main()
    except Fail as e:
        print(f"odin_scenegen: {e}", file=sys.stderr)
        sys.exit(1)
