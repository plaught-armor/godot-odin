#!/usr/bin/env python3
"""Prove Odin structs plain data for godot.save_write and godot.save_load.

    tools/odin_podgen.py --package NAME [--import PATH] SRC_DIR OUT_DIR

Reads every .odin file in SRC_DIR (but gen_ files) for structs marked by a `// pod` line just
above them:

    // pod
    Unit :: struct {
        pos:  godot.Vector3, // 0
        hp:   f32,           // 12
        kind: Unit_Kind,     // 16: an enum u8
        _:    [3]u8,         // 17: padding, written out
    }

and writes OUT_DIR/gen_pod.odin, in package NAME, which imports package godot by its path relative
to OUT_DIR (or PATH, when --import gives one). For each struct it holds:

- `unit_pod :: godot.Pod(Unit){layout = "..."}`, the proof value godot.save_column takes. The
  layout names every field's type and offset, nested structs and each enum value's name and number in
  full: a save file stores it, and a load whose layout differs needs a migration;
- an #assert on the struct's field count, so a field this tool did not read fails the build;
- an #assert on each named field's offset and size, and on the struct's size against the sum of
  its fields' sizes. Odin pads a field to its alignment; this format has no padding it does not
  write, so pad by hand with `_: [N]u8` fields, which save as zero and must load as zero;
- for each enum a field uses, an #assert on its size and on each value, so a changed enum fails
  the build until this tool reruns. Load refuses a value the enum lacks.

Field types: u8 i8 u16 i16 u32 i32 u64 i64 int uint f32 f64, bool b8 b16 b32 b64 (load refuses any
bool but 0 or 1), the godot builtins Vector2/3/4, Vector2i/3i/4i, Color, Quaternion, Basis,
Transform2D, Transform3D, Rect2, Rect2i, Plane, AABB, Projection and Handle, [N]T of any of these,
another marked struct, an enum of SRC_DIR with literal values, and a `distinct` of any of these.

It fails, naming the file, struct and field, on anything that is not plain data or that it does
not fully read: pointers, slices, strings, maps, dynamic arrays, any, typeid, rawptr, unions,
procs, #raw_union, #packed, #align, using, a generic struct, a field tag, an unknown type, or two
structs whose proof names collide.
"""
import argparse
import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from odin_gpugen import Fail, GODOT, godot_imports, read_structs, snake  # noqa: E402

SCALARS = {
    "u8": 1, "i8": 1, "u16": 2, "i16": 2, "u32": 4, "i32": 4, "u64": 8, "i64": 8, "int": 8, "uint": 8,
    "f32": 4, "f64": 8, "bool": 1, "b8": 1, "b16": 2, "b32": 4, "b64": 8,
}
INTS = {"u8", "i8", "u16", "i16", "u32", "i32", "u64", "i64", "int", "uint"}
GODOT_TYPES = {
    "Vector2": 8, "Vector3": 12, "Vector4": 16, "Vector2i": 8, "Vector3i": 12, "Vector4i": 16,
    "Color": 16, "Quaternion": 16, "Basis": 36, "Transform2D": 24, "Transform3D": 48,
    "Rect2": 16, "Rect2i": 16, "Plane": 16, "AABB": 24, "Projection": 64, "Handle": 8,
}
NOT_POD = [
    (r"\^.*|\[\^\].*", "a pointer is an address, not data"),
    (r"\[\].*", "a slice points at memory it does not hold: save it as its own column"),
    (r"\[dynamic\].*", "a dynamic array points at memory it does not hold: save it as its own column"),
    (r"(?:\w+\.)?String|string|cstring|(?:\w+\.)?StringName", "text has no fixed size: use a godot.Text_Column"),
    (r"map\[.*", "a map points at memory it does not hold"),
    (r"any|typeid|rawptr|uintptr", "it is not data the next run can read"),
    (r"union.*|proc.*|bit_set.*|bit_field.*|matrix.*|struct.*|enum.*", "write it as a named, marked type"),
]


class Enum:
    def __init__(self, name, base, values, file, line):
        self.name, self.base, self.values, self.file, self.line = name, base, values, file, line


def read_enums_and_distincts(src):
    """Enums with literal values, and `Name :: distinct T`, of SRC_DIR, by name."""
    enums, distincts = {}, {}
    for f in sorted(pathlib.Path(src).glob("*.odin")):
        if f.name.startswith("gen_"):
            continue
        text = f.read_text()
        for m in re.finditer(r"^(\w+)\s*::\s*distinct\s+([^\n/{]+?)\s*(?://.*)?$", text, re.M):
            distincts[m.group(1)] = (re.sub(r"\s+", "", m.group(2)), f"{f}:{text[:m.start()].count(chr(10)) + 1}")
        for m in re.finditer(r"^(\w+)\s*::\s*enum\s*(\w*)\s*\{([^}]*)\}", text, re.M):
            line = text[: m.start()].count("\n") + 1
            name, base, body = m.group(1), m.group(2) or "int", m.group(3)
            values, nxt = [], 0
            body = re.sub(r"//[^\n]*", "", body)
            for item in [x.strip() for x in body.split(",") if x.strip()]:
                vm = re.fullmatch(r"(\w+)(?:\s*=\s*(-?(?:0x[0-9a-fA-F_]+|[0-9_]+)))?", item)
                if not vm:
                    values = None
                    break
                v = int(vm.group(2).replace("_", ""), 0) if vm.group(2) else nxt
                values.append((vm.group(1), v))
                nxt = v + 1
            enums[name] = Enum(name, base, values, f, line)
    return enums, distincts


class Ctx:
    def __init__(self, structs, enums, distincts):
        self.structs, self.enums, self.distincts = structs, enums, distincts
        self.used_enums = {}


def resolve(t, s, ctx, where, depth=0):
    """(layout text, size) of type text t."""
    if depth > 16:
        raise Fail(f"{where}: {t} nests too deep")
    if t in SCALARS:
        return t, SCALARS[t]
    m = re.fullmatch(r"\[(\d+)\](.+)", t)
    if m:
        n, inner = int(m.group(1)), m.group(2)
        if n < 1:
            raise Fail(f"{where}: an array needs at least one element")
        lay, size = resolve(inner, s, ctx, where, depth + 1)
        return f"[{n}]{lay}", n * size
    m = re.fullmatch(r"(\w+)\.(\w+)", t)
    if m and m.group(1) in s.imports and m.group(2) in GODOT_TYPES:
        return m.group(2), GODOT_TYPES[m.group(2)]
    for pat, reason in NOT_POD:
        if re.fullmatch(pat, t):
            raise Fail(f"{where}: cannot save {t}: {reason}")
    if t in ctx.structs:
        st = ctx.structs[t]
        layout(st, ctx, set())
        return st.layout_text, st.size
    if t in ctx.enums:
        e = ctx.enums[t]
        if e.values is None:
            raise Fail(f"{e.file}:{e.line}: enum {t}: give each value as a literal, or none")
        if e.base not in INTS:
            raise Fail(f"{e.file}:{e.line}: enum {t} has backing type {e.base}, not an integer")
        ctx.used_enums[t] = e
        return f"{t}={e.base}({','.join(f'{n}={v}' for n, v in e.values)})", SCALARS[e.base]
    if t in ctx.distincts:
        inner, dwhere = ctx.distincts[t]
        return resolve(inner, s, ctx, f"{where} (distinct at {dwhere})", depth + 1)
    raise Fail(f"{where}: cannot save {t}: not a scalar, godot builtin, fixed array, enum or // pod struct")


def layout(s, ctx, visiting):
    if s.size is not None:
        return
    if s.name in visiting:
        raise Fail(f"{s.file}:{s.line}: {s.name} contains itself")
    visiting.add(s.name)
    offset, parts = 0, []
    for name, t, line in s.fields:
        where = f"{s.file}:{line}: {s.name}.{name or '_'}"
        lay, size = resolve(t, s, ctx, where)
        s.layout.append((name, t, offset, size))
        parts.append(f"{name or '_'}:{lay}@{offset}")
        offset += size
    s.size = offset
    s.layout_text = f"{s.name}{{{';'.join(parts)}}}/{offset}"
    visiting.discard(s.name)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--package", required=True)
    ap.add_argument("--import", dest="godot_import")
    ap.add_argument("src")
    ap.add_argument("out")
    a = ap.parse_args()
    out = pathlib.Path(a.out).resolve()
    package, structs = read_structs(a.src, "// pod")
    if package is not None and package != a.package:
        raise Fail(f"{a.src} is package {package}, not {a.package}")
    enums, distincts = read_enums_and_distincts(a.src)
    ctx = Ctx(structs, enums, distincts)
    for s in structs.values():
        layout(s, ctx, set())
        if len(s.layout_text) > 65535:
            raise Fail(f"{s.file}:{s.line}: {s.name}'s layout is over 65535 bytes")
    tokens = {}
    for s in structs.values():
        token = f"{snake(s.name)}_pod"
        if token in tokens:
            raise Fail(f"{s.file}:{s.line}: {s.name} and {tokens[token]} both make {token}")
        tokens[token] = s.name
    target = out / "gen_pod.odin"
    if not structs:
        target.unlink(missing_ok=True)
        return
    godot_import = a.godot_import or os.path.relpath(GODOT, out).replace(os.sep, "/")
    src = pathlib.Path(a.src).resolve()
    o = [
        f"// Generated by tools/odin_podgen.py from the // pod structs of package {a.package}. Do not edit.",
        f"package {a.package}",
        "",
        'import "base:intrinsics"',
        f'import "{godot_import}"',
    ]
    for token, name in tokens.items():
        s = structs[name]
        rel = s.file.resolve().relative_to(src).as_posix()
        o += ["", f"// {name}, {rel}:{s.line}: {s.size} bytes."]
        o.append(f'{token} :: godot.Pod({name}){{layout = "{s.layout_text}"}}')
        o.append(f'#assert(intrinsics.type_struct_field_count({name}) == {len(s.fields)}, "{name}: odin_podgen.py read {len(s.fields)} fields: rerun it")')
        o.append(f'#assert(size_of({name}) == {s.size}, "{name}: its fields sum to {s.size} bytes and Odin pads it past that: add padding fields such as _: [3]u8 where Odin aligns")')
        for name_, t, offset, size in s.layout:
            if name_ is None:
                continue
            o.append(f'#assert(offset_of({name}, {name_}) == {offset}, "{name}.{name_}: its fields before sum to {offset} bytes and Odin aligns it past that: add a padding field before it")')
            o.append(f'#assert(size_of(intrinsics.type_field_type({name}, "{name_}")) == {size}, "{name}.{name_}: odin_podgen.py read {t} as {size} bytes: rerun it")')
    for name, e in sorted(ctx.used_enums.items()):
        rel = e.file.resolve().relative_to(src).as_posix()
        o += ["", f"// enum {name}, {rel}:{e.line}."]
        o.append(f'#assert(size_of({name}) == {SCALARS[e.base]}, "{name}: odin_podgen.py read it as enum {e.base}: rerun it")')
        o.append(f'#assert(len({name}) == {len(e.values)}, "{name}: odin_podgen.py read {len(e.values)} values: rerun it")')
        for vname, v in e.values:
            o.append(f'#assert(int({name}.{vname}) == {v}, "{name}.{vname}: odin_podgen.py read it as {v}: rerun it")')
    text = "\n".join(o) + "\n"
    if not target.exists() or target.read_text() != text:
        target.write_text(text)


if __name__ == "__main__":
    try:
        main()
    except Fail as e:
        print(f"odin_podgen: {e}", file=sys.stderr)
        sys.exit(1)
