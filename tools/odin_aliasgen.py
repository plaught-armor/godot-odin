#!/usr/bin/env python3
"""Generate the alias packages under godot/<pkg>/ from the procs of package godot.

Each alias package gives one builtin type or engine class short names: `vector3.length(v)` is
`godot.vector3_length(v)`. Every name is a compile-time alias of the long proc, so a call costs
the same. The packages import godot; godot never imports them.

    tools/odin_aliasgen.py           # rewrites godot/<pkg>/<pkg>.odin in place
    tools/odin_aliasgen.py out/      # writes out/godot/<pkg>/<pkg>.odin instead

It reads the committed godot/*.odin files, so run it after tools/odin_bindgen.py. example/build.sh
writes into a scratch directory this way and compares the result with the committed packages, so
a binding change that leaves a package stale shows as a diff.

Two kinds of package come out:
- Builtin packages (BUILTINS): every public proc of package godot named <prefix>_*, plus a `new`
  alias for the <prefix>_new constructor group. The hand-picked parts (the header's example call,
  the constructor text, prefixes that belong to another builtin type) are data in BUILTINS.
- Class packages: every proc of gen_classes.odin whose method_bind class is that class exactly,
  each of the class's own signals as `signal_<name>`, plus `singleton` where the class has one. The package name is the class's proc prefix with each
  1d/2d/3d split off as _<n>d; CAPITALIZED names the classes whose snake name is an Odin package.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT
GODOT = ROOT / "godot"

# Odin keywords a proc name can collide with: the alias takes a trailing underscore.
ODIN_KEYWORDS = set(
    "map proc struct union enum bit_set bit_field dynamic distinct in not_in cast transmute"
    " auto_cast context defer return import package foreign when where if else for switch case"
    " fallthrough break continue or_else or_return or_break or_continue using matrix typeid nil"
    .split()
)

# Builtin packages, one row each:
#   package, long-name prefix, type, header example call, constructor argument text,
#   prefixes of other builtin types' procs to leave out, extra header lines.
BUILTINS = [
    ("aabb", "aabb", "AABB", "get_center(&box)",
     "(), (AABB) or (position, size: Vector3).", (), ()),
    ("array", "array", "Array", "find(...)",
     "(), (Array), (Array, type, class_name, script) for a typed copy, or any Packed*Array.",
     (), ()),
    ("basis", "basis", "Basis", "inverse(...)",
     "(), (Basis), (Quaternion), (axis: Vector3, angle: float) or (x, y, z: Vector3).", (), ()),
    ("callable", "callable", "Callable", "is_valid(...)",
     "(), (Callable) or (object, method: StringName).", (), ()),
    ("color", "color", "Color", "lerp(...)",
     "(), (Color), (Color, alpha: float), (r, g, b: float), (r, g, b, a: float), (String) or"
     " (String, alpha: float).", (), ()),
    ("dictionary", "dictionary", "Dictionary", "size(...)",
     "(), (Dictionary) or (Dictionary, key_type, key_class_name, key_script, value_type,"
     " value_class_name, value_script) for a typed copy.", (), ()),
    ("node_path", "node_path", "NodePath", "destroy(...)", "(), (NodePath) or (String).", (), ()),
    ("plane", "plane", "Plane", "distance_to(...)",
     "(), (Plane), (normal: Vector3), (normal, d), (normal, point), (a, b, c: Vector3) or"
     " (a, b, c, d: float).", (), ()),
    ("projection", "projection", "Projection", "inverse(...)",
     "(), (Projection), (Transform3D) or (x, y, z, w: Vector4).", (), ()),
    ("quaternion", "quaternion", "Quaternion", "angle_to(...)",
     "(), (Quaternion), (Basis), (axis: Vector3, angle), (arc_from, arc_to: Vector3) or"
     " (x, y, z, w: float).", (), ()),
    ("rect2", "rect2", "Rect2", "abs(...)",
     "(), (Rect2), (Rect2i), (position, size: Vector2) or (x, y, width, height: float).",
     ("rect2i_",), ()),
    ("rect2i", "rect2i", "Rect2i", "abs(...)",
     "(), (Rect2i), (Rect2), (position, size: Vector2i) or (x, y, width, height: int).", (), ()),
    ("rid", "rid", "RID", "get_id(...)", "() or (RID).", (), ()),
    ("signal", "signal", "Signal", "connect(...)",
     "(), (Signal) or (object, signal: StringName).", (), ()),
    ("String", "string", "String", "find(...)", "(), (String), (StringName) or (NodePath).",
     ("string_name_",),
     ("// It is String, not string, so a file that imports it keeps Odin's own `string` type.",)),
    ("string_name", "string_name", "StringName", "find(...)",
     "(), (StringName) or (String).", (), ()),
    ("transform2d", "transform2d", "Transform2D", "inverse(...)",
     "(), (Transform2D), (rotation: float, position: Vector2), (rotation: float, scale: Vector2,"
     " skew: float, position: Vector2) or (x, y, origin: Vector2).", (), ()),
    ("transform3d", "transform3d", "Transform3D", "inverse(...)",
     "(), (Transform3D), (basis: Basis, origin: Vector3), (x, y, z, origin: Vector3) or"
     " (Projection).", (), ()),
    ("vector2", "vector2", "Vector2", "length(...)",
     "(), (Vector2), (Vector2i) or (x, y: float).", ("vector2i_",), ()),
    ("vector2i", "vector2i", "Vector2i", "abs(...)", "(), (Vector2i), (Vector2) or (x, y: int).",
     (), ()),
    ("vector3", "vector3", "Vector3", "length(...)",
     "(), (Vector3), (Vector3i) or (x, y, z: float).", ("vector3i_",), ()),
    ("vector3i", "vector3i", "Vector3i", "abs(...)",
     "(), (Vector3i), (Vector3) or (x, y, z: int).", (), ()),
    ("vector4", "vector4", "Vector4", "length(...)",
     "(), (Vector4), (Vector4i) or (x, y, z, w: float).", ("vector4i_",), ()),
    ("vector4i", "vector4i", "Vector4i", "abs(...)",
     "(), (Vector4i), (Vector4) or (x, y, z, w: int).", (), ()),
]
for _elem in ["byte", "int32", "int64", "float32", "float64", "string", "vector2", "vector3",
              "vector4", "color"]:
    _type = "Packed" + _elem.capitalize() + "Array"
    _name = f"packed_{_elem}_array"
    BUILTINS.append((_name, _name, _type, "find(...)", f"(), ({_type}) or (Array).", (), ()))

# Class packages whose snake name is an Odin base/core/vendor package name: Odin needs package
# names unique across a program, and its check is case-sensitive, so these are capitalized.
CAPITALIZED = {
    "OS": "OS", "Thread": "Thread", "Time": "Time", "Image": "Image", "Crypto": "Crypto",
    "Noise": "Noise", "TextEdit": "TextEdit",
}

# The header's example call of a class package: the first of these methods the class has, or
# else its first method.
CLASS_EXAMPLES = [
    "body_create", "canvas_item_create", "map_create", "create", "intersect_ray",
    "get_global_transform", "get_bone_pose", "set_instance_transform", "get_vertices",
    "set_shape", "get_path_type",
]


def alias_name(method):
    return method + "_" if method in ODIN_KEYWORDS else method


def header(type_name, pkg, example, long_example, keywords, extra):
    lines = [
        f"// Short names for the {type_name} procs of package godot: `{pkg}.{example}` is",
        f"// `godot.{long_example}`. Each name is an alias resolved at compile time, so a call costs",
        "// the same as the long name. This package imports godot; godot never imports it.",
    ]
    lines += extra
    if keywords:
        quoted = ", ".join(f"`{k}`" for k in keywords)
        lines.append(f"// {quoted}, an Odin keyword, takes a trailing underscore.")
    return lines


def write_package(pkg, lines):
    path = OUT / "godot" / pkg / f"{pkg}.odin"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n")


def public_procs():
    """Every top-level declaration name in godot/*.odin not marked @(private)."""
    names = set()
    for path in sorted(GODOT.glob("*.odin")):
        prev = ""
        for line in path.read_text().split("\n"):
            match = re.match(r"^([a-z0-9_]+) ::", line)
            if match and "@(private" not in prev:
                names.add(match.group(1))
            prev = line
    return names


def collation_key(name):
    """Orders like `sort` in an en_US locale, which the first builtin packages were sorted by:
    underscores are ignored, then break ties."""
    return (name.replace("_", ""), name)


def emit_builtins(names, class_proc_names):
    """Writes one package per BUILTINS row. Engine class procs that share the prefix (ColorRect's
    color_rect_*, PlaneMesh's plane_mesh_*) belong to the class packages and are left out."""
    for pkg, prefix, type_name, example, ctor, skip, extra in BUILTINS:
        methods = sorted(
            (
                n[len(prefix) + 1:] for n in names
                if n.startswith(prefix + "_")
                and not n.startswith(prefix + "_new")
                and not (skip and n.startswith(skip))
                and n not in class_proc_names
            ),
            key=collation_key,
        )
        aliases = [(alias_name(m), m) for m in methods]
        keywords = [m for m in methods if m in ODIN_KEYWORDS]
        width = max(len(a) for a, _ in aliases + [("new", "")])
        lines = header(type_name, pkg, example, f"{prefix}_{example}", keywords, list(extra))
        lines += [f"package {pkg}", "", 'import "../../godot"', "", f"{type_name} :: godot.{type_name}", ""]
        lines += [f"// The constructors, picked by the argument types: {ctor}"]
        lines += [f"{'new'.ljust(width)} :: godot.{prefix}_new", ""]
        lines += [f"{a.ljust(width)} :: godot.{prefix}_{m}" for a, m in aliases]
        write_package(pkg, lines)


def class_procs():
    """Maps each engine class to its (proc name, method name) pairs, by the method_bind line. A
    signal's proc, by its engine_signal line, gives the pair (proc name, signal_<name>)."""
    by_class = {}
    current = None
    for line in (GODOT / "gen_classes.odin").read_text().split("\n"):
        match = re.match(r"^(\w+) :: proc", line)
        if match:
            current = match.group(1)
            continue
        if current is None:
            continue
        bind = re.search(r'method_bind\("(\w+)", "(\w+)"', line)
        signal = re.search(r'engine_signal\(&__sn, "(\w+)", "(\w+)"', line)
        if bind or signal:
            klass, method = (bind or signal).groups()
            if signal:
                method = "signal_" + method
            if not current.endswith("_" + method):
                sys.exit(f"odin_aliasgen: {current} does not end in its method name {method}")
            by_class.setdefault(klass, []).append((current, method))
            current = None
        elif line == "}":
            current = None
    return by_class


def class_package_name(klass, prefix):
    if klass in CAPITALIZED:
        return CAPITALIZED[klass]

    def split(match):
        after = match.string[match.end():match.end() + 1]
        return f"_{match.group(1)}d" + ("_" if after and after != "_" else "")

    return re.sub(r"_?([123])_?d(?=(_|$|[a-z0-9]))", split, prefix)


def emit_classes(names, by_class):
    made = {}
    for klass, procs in sorted(by_class.items()):
        prefixes = {proc[:-len(method) - 1] for proc, method in procs}
        if len(prefixes) != 1:
            sys.exit(f"odin_aliasgen: {klass} has procs under several prefixes: {sorted(prefixes)}")
        prefix = prefixes.pop()
        pkg = class_package_name(klass, prefix)
        if pkg.lower() in made:
            sys.exit(f"odin_aliasgen: {klass} and {made[pkg.lower()]} both map to package {pkg}")
        made[pkg.lower()] = klass
        methods = sorted(method for _, method in procs)
        aliases = [(alias_name(m), m) for m in methods]
        keywords = [m for m in methods if m in ODIN_KEYWORDS]
        has_singleton = f"{prefix}_singleton" in names
        width = max(len(a) for a, _ in aliases + ([("singleton", "")] if has_singleton else []))
        example = next((m for m in CLASS_EXAMPLES if m in methods), methods[0])
        lines = header(klass, pkg, f"{example}(...)", f"{prefix}_{example}(...)", keywords, [])
        lines += [f"package {pkg}", "", 'import "../../godot"', "", f"{klass} :: godot.{klass}", ""]
        if has_singleton:
            lines += [f"{'singleton'.ljust(width)} :: godot.{prefix}_singleton", ""]
        lines += [f"{a.ljust(width)} :: godot.{prefix}_{m}" for a, m in aliases]
        write_package(pkg, lines)


def main():
    names = public_procs()
    by_class = class_procs()
    class_proc_names = {proc for procs in by_class.values() for proc, _ in procs}
    emit_builtins(names, class_proc_names)
    emit_classes(names, by_class)
    return 0


if __name__ == "__main__":
    sys.exit(main())
