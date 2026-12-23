#!/usr/bin/env python3
"""Generate the alias packages under godot/<Type>/ from the procs of package godot.

Each alias package gives one builtin type or engine class short names: `Vector3.length(v)` is
`godot.vector3_length(v)`. Every name is a compile-time alias of the long proc, so a call costs
the same. The packages import godot; godot never imports them.

    tools/odin_aliasgen.py           # rewrites godot/<Type>/<Type>.odin in place
    tools/odin_aliasgen.py out/      # writes out/godot/<Type>/<Type>.odin instead

It reads the committed godot/*.odin files, so run it after tools/odin_bindgen.py. example/build.sh
writes into a scratch directory this way and compares the result with the committed packages, so
a binding change that leaves a package stale shows as a diff.

Two kinds of package come out:
- Builtin packages (BUILTINS): every public proc of package godot named <prefix>_*, plus a `new`
  alias for the <prefix>_new constructor group. The hand-picked parts (the header's example call,
  the constructor text, prefixes that belong to another builtin type) are data in BUILTINS.
- Class packages: every proc of gen_classes.odin whose method_bind class is that class exactly,
  each of the class's own signals as `signal_<name>`, plus `singleton` where the class has one.
Both kinds also hold the type's constants from gen_constants.odin, `Vector3.UP` and
`Node.NOTIFICATION_READY`.
Every package takes its type's Godot name, folder and package both: godot/Node is `package Node`,
godot/Vector3 is `package Vector3`.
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
#   long-name prefix, type (its Godot name, also the package name), header example call,
#   constructor argument text, prefixes of other builtin types' procs to leave out.
BUILTINS = [
    ("aabb", "AABB", "get_center(&box)",
     "(), (AABB) or (position, size: Vector3).", ()),
    ("array", "Array", "find(...)",
     "(), (Array), (Array, type, class_name, script) for a typed copy, or any Packed*Array.",
     ()),
    ("basis", "Basis", "inverse(...)",
     "(), (Basis), (Quaternion), (axis: Vector3, angle: float) or (x, y, z: Vector3).", ()),
    ("callable", "Callable", "is_valid(...)",
     "(), (Callable) or (object, method: StringName).", ()),
    ("color", "Color", "lerp(...)",
     "(), (Color), (Color, alpha: float), (r, g, b: float), (r, g, b, a: float), (String) or"
     " (String, alpha: float).", ()),
    ("dictionary", "Dictionary", "size(...)",
     "(), (Dictionary) or (Dictionary, key_type, key_class_name, key_script, value_type,"
     " value_class_name, value_script) for a typed copy.", ()),
    ("node_path", "NodePath", "destroy(...)", "(), (NodePath) or (String).", ()),
    ("plane", "Plane", "distance_to(...)",
     "(), (Plane), (normal: Vector3), (normal, d), (normal, point), (a, b, c: Vector3) or"
     " (a, b, c, d: float).", ()),
    ("projection", "Projection", "inverse(...)",
     "(), (Projection), (Transform3D) or (x, y, z, w: Vector4).", ()),
    ("quaternion", "Quaternion", "angle_to(...)",
     "(), (Quaternion), (Basis), (axis: Vector3, angle), (arc_from, arc_to: Vector3) or"
     " (x, y, z, w: float).", ()),
    ("rect2", "Rect2", "abs(...)",
     "(), (Rect2), (Rect2i), (position, size: Vector2) or (x, y, width, height: float).",
     ("rect2i_",)),
    ("rect2i", "Rect2i", "abs(...)",
     "(), (Rect2i), (Rect2), (position, size: Vector2i) or (x, y, width, height: int).", ()),
    ("rid", "RID", "get_id(...)", "() or (RID).", ()),
    ("signal", "Signal", "connect(...)",
     "(), (Signal) or (object, signal: StringName).", ()),
    ("string", "String", "find(...)", "(), (String), (StringName) or (NodePath).",
     ("string_name_",)),
    ("string_name", "StringName", "find(...)",
     "(), (StringName) or (String).", ()),
    ("transform2d", "Transform2D", "inverse(...)",
     "(), (Transform2D), (rotation: float, position: Vector2), (rotation: float, scale: Vector2,"
     " skew: float, position: Vector2) or (x, y, origin: Vector2).", ()),
    ("transform3d", "Transform3D", "inverse(...)",
     "(), (Transform3D), (basis: Basis, origin: Vector3), (x, y, z, origin: Vector3) or"
     " (Projection).", ()),
    ("vector2", "Vector2", "length(...)",
     "(), (Vector2), (Vector2i) or (x, y: float).", ("vector2i_",)),
    ("vector2i", "Vector2i", "abs(...)", "(), (Vector2i), (Vector2) or (x, y: int).",
     ()),
    ("vector3", "Vector3", "length(...)",
     "(), (Vector3), (Vector3i) or (x, y, z: float).", ("vector3i_",)),
    ("vector3i", "Vector3i", "abs(...)",
     "(), (Vector3i), (Vector3) or (x, y, z: int).", ()),
    ("vector4", "Vector4", "length(...)",
     "(), (Vector4), (Vector4i) or (x, y, z, w: float).", ("vector4i_",)),
    ("vector4i", "Vector4i", "abs(...)",
     "(), (Vector4i), (Vector4) or (x, y, z, w: int).", ()),
]
for _elem in ["byte", "int32", "int64", "float32", "float64", "string", "vector2", "vector3",
              "vector4", "color"]:
    _type = "Packed" + _elem.capitalize() + "Array"
    _name = f"packed_{_elem}_array"
    BUILTINS.append((_name, _type, "find(...)", f"(), ({_type}) or (Array).", ()))

# The header's example call of a class package: the first of these methods the class has, or
# else its first method.
CLASS_EXAMPLES = [
    "body_create", "canvas_item_create", "map_create", "create", "intersect_ray",
    "get_global_transform", "get_bone_pose", "set_instance_transform", "get_vertices",
    "set_shape", "get_path_type",
]


def alias_name(method):
    return method + "_" if method in ODIN_KEYWORDS else method


def type_constants():
    """Maps each type of gen_constants.odin to the names of its constants, in the file's order."""
    by_type = {}
    for line in (GODOT / "gen_constants.odin").read_text().split("\n"):
        match = re.match(r"^([A-Za-z0-9]+)_([A-Z][A-Z0-9_]*) ::", line)
        if match:
            by_type.setdefault(match.group(1), []).append(match.group(2))
        elif "::" in line:
            sys.exit(f"odin_aliasgen: no type and name in gen_constants.odin's line: {line}")
    return by_type


def constant_lines(type_name, constants):
    """The alias lines of a type's constants, or none."""
    names = constants.get(type_name, [])
    width = max((len(n) for n in names), default=0)
    return [f"{n.ljust(width)} :: godot.{type_name}_{n}" for n in names] + ([""] if names else [])


def header(type_name, pkg, example, long_example, keywords):
    lines = [
        f"// Short names for the {type_name} procs of package godot: `{pkg}.{example}` is",
        f"// `godot.{long_example}`. Each name is an alias resolved at compile time, so a call costs",
        "// the same as the long name. This package imports godot; godot never imports it.",
    ]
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


def emit_builtins(names, class_proc_names, constants):
    """Writes one package per BUILTINS row. Engine class procs that share the prefix (ColorRect's
    color_rect_*, PlaneMesh's plane_mesh_*) belong to the class packages and are left out."""
    for prefix, type_name, example, ctor, skip in BUILTINS:
        pkg = type_name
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
        lines = header(type_name, pkg, example, f"{prefix}_{example}", keywords)
        lines += [f"package {pkg}", "", 'import "../../godot"', "", f"{type_name} :: godot.{type_name}", ""]
        lines += constant_lines(type_name, constants)
        lines += [f"// The constructors, picked by the argument types: {ctor}"]
        lines += [f"{'new'.ljust(width)} :: godot.{prefix}_new", ""]
        lines += [f"{a.ljust(width)} :: godot.{prefix}_{m}" for a, m in aliases]
        write_package(pkg, lines)


def class_procs():
    """Maps each engine class to its (proc name, method name) pairs, by the method_bind_once line. A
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
        bind = re.search(r'method_bind_once\(&__mb_word, "(\w+)", "(\w+)"', line)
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


def emit_classes(names, by_class, constants):
    made = {}
    for klass, procs in sorted(by_class.items()):
        prefixes = {proc[:-len(method) - 1] for proc, method in procs}
        if len(prefixes) != 1:
            sys.exit(f"odin_aliasgen: {klass} has procs under several prefixes: {sorted(prefixes)}")
        prefix = prefixes.pop()
        pkg = klass
        if pkg.lower() in made:
            sys.exit(f"odin_aliasgen: {klass} and {made[pkg.lower()]} both map to package {pkg}")
        made[pkg.lower()] = klass
        methods = sorted(method for _, method in procs)
        aliases = [(alias_name(m), m) for m in methods]
        keywords = [m for m in methods if m in ODIN_KEYWORDS]
        has_singleton = f"{prefix}_singleton" in names
        width = max(len(a) for a, _ in aliases + ([("singleton", "")] if has_singleton else []))
        example = next((m for m in CLASS_EXAMPLES if m in methods), methods[0])
        lines = header(klass, pkg, f"{example}(...)", f"{prefix}_{example}(...)", keywords)
        lines += [f"package {pkg}", "", 'import "../../godot"', "", f"{klass} :: godot.{klass}", ""]
        lines += constant_lines(klass, constants)
        if has_singleton:
            lines += [f"{'singleton'.ljust(width)} :: godot.{prefix}_singleton", ""]
        lines += [f"{a.ljust(width)} :: godot.{prefix}_{m}" for a, m in aliases]
        write_package(pkg, lines)


def main():
    names = public_procs()
    by_class = class_procs()
    class_proc_names = {proc for procs in by_class.values() for proc, _ in procs}
    constants = type_constants()
    emit_builtins(names, class_proc_names, constants)
    emit_classes(names, by_class, constants)
    unpackaged = [t for t in constants if not (OUT / "godot" / t).is_dir()]
    if unpackaged:
        sys.exit(f"odin_aliasgen: constants of types with no alias package: {unpackaged}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
