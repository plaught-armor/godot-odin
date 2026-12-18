#!/usr/bin/env python3
"""Check Odin structs against GLSL's std430 layout and write their GLSL twins.

    tools/odin_gpugen.py --package NAME --glsl GLSL_FILE [--import PATH] SRC_DIR OUT_DIR

Reads every .odin file in SRC_DIR (but gen_ files) for structs marked by a `// std430` line just
above them:

    // std430
    Particle :: struct {
        pos:  godot.Vector3, // 0
        life: f32,           // 12: a scalar fills the end of a vec3
        vel:  godot.Vector4, // 16
    }

and writes OUT_DIR/gen_gpu.odin, in package NAME, which imports package godot by its path relative
to OUT_DIR (or PATH, when --import gives one). For each struct it holds:

- `particle_std430 :: godot.Std430(Particle){}`, the proof value the godot.gpu_buffer_ procs take;
- an #assert on the struct's field count, so a field this tool did not read fails the build;
- an #assert on each named field's offset and size and on the struct's size, each against what
  std430 gives, so Odin's layout differing from the GPU's fails the build, naming the field.

GLSL_FILE gets the GLSL struct of each, nested structs first, for a shader to `#include`. Name it
.glslinc, not .glsl, so the engine does not import it as a shader of its own.

Field types: f32, i32, u32 and b32 (float, int, uint, bool); [2]..[4] of those (vectors);
godot.Vector2/3/4, Vector2i/3i/4i and Color; matrix[4,4]f32 (mat4: Odin's matrix is column-major
as GLSL's is); [N]T of any of these but a 3-vector; another marked struct. std430 aligns a
2-vector to 8 and a 3- or 4-vector or mat4 to 16, which Odin does not: pad with `_: f32` fields,
which become `float _pad0;` and so on. A 3-vector is 12 bytes, and a scalar may fill its last 4.

It fails, naming the file, struct and field, on anything it does not fully read: #packed, #align,
#raw_union, using, a generic or distinct struct, a struct not one field per line, a field tag, a
type it cannot map (f64, bool, 8- or 16-bit ints, pointers, slices, other structs), an array of
3-vectors, a name GLSL reserves, or two structs whose proof names collide.
"""
import argparse
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
GODOT = ROOT / "godot"

SCALARS = {"f32": "float", "i32": "int", "u32": "uint", "b32": "bool"}
VEC_PREFIX = {"f32": "vec", "i32": "ivec", "u32": "uvec", "b32": "bvec"}
GODOT_TYPES = {
    "Vector2": ("f32", 2), "Vector3": ("f32", 3), "Vector4": ("f32", 4), "Color": ("f32", 4),
    "Vector2i": ("i32", 2), "Vector3i": ("i32", 3), "Vector4i": ("i32", 4),
}
VEC_LAYOUT = {2: (8, 8), 3: (12, 16), 4: (16, 16)}

GLSL_RESERVED = set(
    "attribute const uniform varying buffer shared coherent volatile restrict readonly writeonly"
    " atomic_uint layout centroid flat smooth noperspective patch sample break continue do for while"
    " switch case default if else subroutine in out inout float double int void bool true false"
    " invariant precise discard return mat2 mat3 mat4 dmat2 dmat3 dmat4 mat2x2 mat2x3 mat2x4 mat3x2"
    " mat3x3 mat3x4 mat4x2 mat4x3 mat4x4 vec2 vec3 vec4 ivec2 ivec3 ivec4 bvec2 bvec3 bvec4 dvec2"
    " dvec3 dvec4 uint uvec2 uvec3 uvec4 lowp mediump highp precision sampler1D sampler2D sampler3D"
    " samplerCube image1D image2D image3D struct common partition active asm class union enum"
    " typedef template this resource goto inline noinline public static extern external interface"
    " long short half fixed unsigned superp input output hvec2 hvec3 hvec4 fvec2 fvec3 fvec4"
    " filter sizeof cast namespace using"
    .split()
)


class Fail(Exception):
    pass


def snake(name):
    t = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", name)
    t = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1_\2", t)
    return t.lower()


def glsl_name(name, where):
    if name in GLSL_RESERVED or name.startswith("gl_") or "__" in name:
        raise Fail(f"{where}: {name} is a name GLSL reserves; rename it")
    return name


class Struct:
    def __init__(self, name, file, line):
        self.name, self.file, self.line = name, file, line
        self.fields = []  # (name or None for _, type text, line)
        self.size = self.align = None
        self.layout = []  # (name or None, glsl type, glsl suffix, offset, size, align)


def godot_imports(text, file):
    """Names this file imports package godot under."""
    names = set()
    for alias, path in re.findall(r'^import\s+(?:(\w+)\s+)?"([^"]+)"', text, re.M):
        if ":" in path:
            continue
        if (file.parent / path).resolve() == GODOT:
            names.add(alias or pathlib.PurePosixPath(path).name)
    return names


def read_structs(src, marker="// std430"):
    """The package name and the structs marked by a `marker` line, by name. podgen shares it."""
    structs = {}
    package = None
    for f in sorted(pathlib.Path(src).glob("*.odin")):
        if f.name.startswith("gen_"):
            continue
        text = f.read_text()
        m = re.search(r"^package\s+(\w+)", text, re.M)
        if m:
            package = package or m.group(1)
        lines = text.split("\n")
        imports = godot_imports(text, f)
        i = 0
        while i < len(lines):
            if lines[i].strip() != marker:
                i += 1
                continue
            where = f"{f}:{i + 1}"
            i += 1
            while i < len(lines) and lines[i].strip() == "":
                i += 1
            if i == len(lines):
                raise Fail(f"{where}: {marker} marks nothing")
            head = lines[i]
            m = re.fullmatch(r"(\w+) :: struct \{", head.rstrip())
            if not m:
                raise Fail(
                    f"{f}:{i + 1}: {marker} must mark `Name :: struct {{` alone on its line, with no "
                    f"#packed, #align, #raw_union, distinct or parameters; found {head.strip()!r}"
                )
            s = Struct(m.group(1), f, i + 1)
            if s.name in structs:
                raise Fail(f"{f}:{i + 1}: {s.name} is marked twice")
            s.imports = imports
            i += 1
            while True:
                if i == len(lines):
                    raise Fail(f"{f}:{s.line}: {s.name} has no closing }} on a line of its own")
                raw = lines[i]
                body = re.sub(r"//.*", "", raw).strip()
                if body == "}":
                    break
                if body == "":
                    i += 1
                    continue
                if "/*" in body or "`" in body or "#" in body or body.startswith("using "):
                    raise Fail(f"{f}:{i + 1}: {s.name}: cannot read {raw.strip()!r}: no using, tags, directives or block comments")
                fm = re.fullmatch(r"([A-Za-z_]\w*(?:\s*,\s*[A-Za-z_]\w*)*)\s*:\s*(.+?)\s*,?", body)
                if not fm:
                    raise Fail(f"{f}:{i + 1}: {s.name}: cannot read the field {raw.strip()!r}: one `name: Type,` a line")
                for n in re.split(r"\s*,\s*", fm.group(1)):
                    if n == "using":
                        raise Fail(f"{f}:{i + 1}: {s.name}: using fields are not read")
                    s.fields.append((None if n == "_" else n, re.sub(r"\s+", "", fm.group(2)), i + 1))
                i += 1
            if not s.fields:
                raise Fail(f"{f}:{s.line}: {s.name} has no fields")
            structs[s.name] = s
    return package, structs


def resolve(t, s, structs, where):
    """(glsl base type, glsl array suffix, size, align, nested struct name or None) for type text t."""
    if t in SCALARS:
        return SCALARS[t], "", 4, 4, None
    m = re.fullmatch(r"\[(\d+)\](.+)", t)
    if m:
        n, inner = int(m.group(1)), m.group(2)
        if inner in SCALARS and n in VEC_LAYOUT:
            size, align = VEC_LAYOUT[n]
            return f"{VEC_PREFIX[inner]}{n}", "", size, align, None
        if n < 1:
            raise Fail(f"{where}: an array needs at least one element")
        base, suffix, size, align, nested = resolve(inner, s, structs, where)
        if size == 12 and align == 16:
            raise Fail(f"{where}: [{n}]{inner}: std430 strides an array of 3-vectors by 16 bytes, Odin by 12; use [{n}] of a 4-vector")
        stride = -(-size // align) * align
        return base, f"[{n}]{suffix}", n * stride, align, nested
    if t == "matrix[4,4]f32":
        return "mat4", "", 64, 16, None
    m = re.fullmatch(r"(\w+)\.(\w+)", t)
    if m and m.group(1) in s.imports and m.group(2) in GODOT_TYPES:
        scalar, n = GODOT_TYPES[m.group(2)]
        size, align = VEC_LAYOUT[n]
        return f"{VEC_PREFIX[scalar]}{n}", "", size, align, None
    if t in structs:
        layout(structs[t], structs, set())
        return t, "", structs[t].size, structs[t].align, t
    hint = {
        "f64": "GLSL double needs an extension: use f32",
        "bool": "Odin bool is 1 byte: use b32",
        "i8": "std430 has no 8-bit ints: use i32", "u8": "std430 has no 8-bit ints: use u32",
        "i16": "std430 has no 16-bit ints: use i32", "u16": "std430 has no 16-bit ints: use u32",
        "int": "Odin int is 8 bytes: use i32", "uint": "Odin uint is 8 bytes: use u32",
        "f16": "use f32", "i64": "use i32", "u64": "use u32",
    }.get(t, "a scalar, vector, matrix[4,4]f32, fixed array or another // std430 struct")
    raise Fail(f"{where}: cannot map {t} to std430 ({hint})")


def layout(s, structs, visiting):
    if s.size is not None:
        return
    if s.name in visiting:
        raise Fail(f"{s.file}:{s.line}: {s.name} contains itself")
    visiting.add(s.name)
    glsl_name(s.name, f"{s.file}:{s.line}")
    offset, align, pads = 0, 4, 0
    used = set()
    s.deps = []
    for name, t, line in s.fields:
        where = f"{s.file}:{line}: {s.name}.{name or '_'}"
        base, suffix, size, falign, nested = resolve(t, s, structs, where)
        if nested and nested not in s.deps:
            s.deps.append(nested)
        offset = -(-offset // falign) * falign
        if name is None:
            gname = f"_pad{pads}"
            pads += 1
        else:
            gname = glsl_name(name, where)
        if gname in used:
            raise Fail(f"{where}: two fields are {gname} in GLSL")
        used.add(gname)
        s.layout.append((name, base, suffix, offset, size, falign, t))
        offset += size
        align = max(align, falign)
        s.layout[-1] = s.layout[-1] + (gname,)
    s.align = align
    s.size = -(-offset // align) * align
    visiting.discard(s.name)


def why(t, align):
    if align == 16:
        return "std430 aligns it to 16"
    if align == 8:
        return "std430 aligns a 2-vector to 8"
    return "it follows the field before"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--package", required=True)
    ap.add_argument("--glsl", required=True)
    ap.add_argument("--import", dest="godot_import")
    ap.add_argument("src")
    ap.add_argument("out")
    a = ap.parse_args()
    out = pathlib.Path(a.out).resolve()
    package, structs = read_structs(a.src)
    if package is not None and package != a.package:
        raise Fail(f"{a.src} is package {package}, not {a.package}")
    for s in structs.values():
        layout(s, structs, set())
    tokens = {}
    for s in structs.values():
        token = f"{snake(s.name)}_std430"
        if token in tokens:
            raise Fail(f"{s.file}:{s.line}: {s.name} and {tokens[token]} both make {token}")
        tokens[token] = s.name
    target = out / "gen_gpu.odin"
    glsl = pathlib.Path(a.glsl)
    if not structs:
        target.unlink(missing_ok=True)
        glsl.unlink(missing_ok=True)
        return
    godot_import = a.godot_import or os.path.relpath(GODOT, out).replace(os.sep, "/")
    src = pathlib.Path(a.src).resolve()
    o = [
        f"// Generated by tools/odin_gpugen.py from the // std430 structs of package {a.package}. Do not edit.",
        f"package {a.package}",
        "",
        'import "base:intrinsics"',
        f'import "{godot_import}"',
    ]
    for token, name in tokens.items():
        s = structs[name]
        rel = s.file.resolve().relative_to(src).as_posix()
        o += ["", f"// {name}, {rel}:{s.line}: {s.size} bytes, aligned to {s.align}."]
        o.append(f"{token} :: godot.Std430({name}){{}}")
        o.append(f'#assert(intrinsics.type_struct_field_count({name}) == {len(s.fields)}, "{name}: odin_gpugen.py read {len(s.fields)} fields: rerun it")')
        o.append(f'#assert(size_of({name}) == {s.size}, "{name}: std430 makes it {s.size} bytes, a multiple of its alignment {s.align}: pad its end")')
        for name_, base, suffix, offset, size, falign, t, gname in s.layout:
            if name_ is None:
                continue
            o.append(f'#assert(offset_of({name}, {name_}) == {offset}, "{name}.{name_}: std430 puts it at byte {offset}, as {why(t, falign)}: pad before it")')
            o.append(f'#assert(size_of(intrinsics.type_field_type({name}, "{name_}")) == {size}, "{name}.{name_}: std430 makes {t} {size} bytes")')
    text = "\n".join(o) + "\n"
    order, done = [], set()

    def visit(n):
        if n in done:
            return
        done.add(n)
        for d in structs[n].deps:
            visit(d)
        order.append(n)

    for n in structs:
        visit(n)
    g = [f"// Generated by tools/odin_gpugen.py from the // std430 structs of package {a.package}. Do not edit."]
    for n in order:
        s = structs[n]
        g += ["", f"struct {n} {{"]
        for name_, base, suffix, offset, size, falign, t, gname in s.layout:
            g.append(f"\t{base} {gname}{suffix}; // {offset}")
        g.append("};")
    gtext = "\n".join(g) + "\n"
    for path, body in ((target, text), (glsl, gtext)):
        if not path.exists() or path.read_text() != body:
            path.write_text(body)


if __name__ == "__main__":
    try:
        main()
    except Fail as e:
        print(f"odin_gpugen: {e}", file=sys.stderr)
        sys.exit(1)
