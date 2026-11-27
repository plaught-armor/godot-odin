"""Debugger pretty-printers for the Odin bindings' Godot types, for gdb and lldb.

Shows godot::String, StringName, NodePath, Variant, Array, Dictionary and the Packed*Array types as
their values instead of `_opaque` words. Each reads the engine's storage as Godot 4.7-stable lays
it out, the same layouts the bindings prove at load (godot/access.odin, array.odin,
dictionary.odin, node_path.odin, packed.odin, variant.odin); a read that fails shows `<?>`.

    gdb:  source tools/godot_pretty.py
    lldb: command script import tools/godot_pretty.py

tools/debug.sh starts the engine under either with this loaded.
"""

import math
import re
import struct

# How many elements a container shows, and how deep containers nest, before "...".
LIMIT = 32
DEPTH = 3

# CowData: the element count sits 16 bytes before the elements. A String's count includes its NUL.
COW_SIZE_OFFSET = 16
# StringName's _Data: its String after a 32-bit reference count and static count.
NAME_TEXT_OFFSET = 8
# NodePath's Data: names and subnames (Vector<StringName>, element pointer one word in) and the
# absolute flag.
NODE_PATH_NAMES_OFFSET = 16
NODE_PATH_SUBNAMES_OFFSET = 32
NODE_PATH_ABSOLUTE_OFFSET = 56
# ArrayPrivate: its Vector<Variant> element pointer after the reference count and the write proxy.
ARRAY_DATA_OFFSET = 16
# DictionaryPrivate: its HashMap after the reference count and read-only pointer; in it the
# insertion-order head and the size. Each element: next, prev, key and value.
DICT_HEAD_OFFSET = 16 + 16
DICT_SIZE_OFFSET = 16 + 36
DICT_ELEMENT_KEY = 16
DICT_ELEMENT_VALUE = 40
# Variant: a 32-bit type, then its payload 8 bytes in.
VARIANT_SIZE = 24
VARIANT_DATA_OFFSET = 8
# Variant's PackedArrayRef<T> (core/variant/variant.h): a vtable, a reference count, then the
# Vector<T>, whose element pointer is one word in. The bindings never read this one, so only the
# printers' own test proves it.
PACKED_REF_DATA_OFFSET = 24

# Each packed array: its element size and how to show one element at an address.
PACKED = {
	"PackedByteArray": (1, lambda m, a: str(m.u8(a))),
	"PackedInt32Array": (4, lambda m, a: str(m.unpack("<i", a, 4))),
	"PackedInt64Array": (8, lambda m, a: str(m.i64(a))),
	"PackedFloat32Array": (4, lambda m, a: fmt_float(m.unpack("<f", a, 4))),
	"PackedFloat64Array": (8, lambda m, a: fmt_float(m.f64(a))),
	"PackedStringArray": (8, lambda m, a: quote(read_string(m, a))),
	"PackedVector2Array": (8, lambda m, a: vec(m, a, "<2f")),
	"PackedVector3Array": (12, lambda m, a: vec(m, a, "<3f")),
	"PackedColorArray": (16, lambda m, a: vec(m, a, "<4f")),
	"PackedVector4Array": (16, lambda m, a: vec(m, a, "<4f")),
}

# Variant type names, by type tag.
VARIANT_TYPES = [
	"nil", "bool", "int", "float", "String", "Vector2", "Vector2i", "Rect2", "Rect2i", "Vector3",
	"Vector3i", "Transform2D", "Vector4", "Vector4i", "Plane", "Quaternion", "AABB", "Basis",
	"Transform3D", "Projection", "Color", "StringName", "NodePath", "RID", "Object", "Callable",
	"Signal", "Dictionary", "Array", "PackedByteArray", "PackedInt32Array", "PackedInt64Array",
	"PackedFloat32Array", "PackedFloat64Array", "PackedStringArray", "PackedVector2Array",
	"PackedVector3Array", "PackedColorArray", "PackedVector4Array",
]
# Inline vector payloads: struct format.
VARIANT_VECTORS = {
	"Vector2": "<2f", "Vector2i": "<2i", "Rect2": "<4f", "Rect2i": "<4i", "Vector3": "<3f",
	"Vector3i": "<3i", "Vector4": "<4f", "Vector4i": "<4i", "Plane": "<4f", "Quaternion": "<4f",
	"Color": "<4f",
}

TYPE_NAME = re.compile(r"^godot::(String|StringName|NodePath|Variant|Array|Dictionary|Packed\w+Array)$")


class Unreadable(Exception):
	pass


class Memory:
	"""Reads the debuggee's memory; `read(addr, n)` comes from the debugger adapter."""

	def __init__(self, read):
		self.read = read

	def unpack(self, fmt, addr, n):
		return struct.unpack(fmt, self.read(addr, n))[0]

	def u8(self, a): return self.unpack("<B", a, 1)
	def u32(self, a): return self.unpack("<I", a, 4)
	def i64(self, a): return self.unpack("<q", a, 8)
	def u64(self, a): return self.unpack("<Q", a, 8)
	def f64(self, a): return self.unpack("<d", a, 8)


def fmt_float(f):
	if not math.isfinite(f) or f != int(f) or abs(f) >= 1e16:
		return repr(f)
	return "%.1f" % f


def quote(s):
	return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def vec(m, addr, fmt):
	values = struct.unpack(fmt, m.read(addr, struct.calcsize(fmt)))
	return "(" + ", ".join(fmt_float(v) if isinstance(v, float) else str(v) for v in values) + ")"


def cow(m, ptr_addr):
	"""The element pointer and count of the CowData whose pointer sits at `ptr_addr`."""
	p = m.u64(ptr_addr)
	if p == 0:
		return 0, 0
	n = m.i64(p - COW_SIZE_OFFSET)
	if n < 0 or n > 1 << 32:
		raise Unreadable()
	return p, n


def read_string(m, addr):
	p, n = cow(m, addr)
	if n <= 1:
		return ""
	shown = min(n - 1, 4096)
	chars = struct.unpack("<%dI" % shown, m.read(p, shown * 4))
	text = "".join(chr(c) if c < 0x110000 else "\ufffd" for c in chars)
	return text + ("..." if shown < n - 1 else "")


def read_name(m, addr):
	d = m.u64(addr)
	return "" if d == 0 else read_string(m, d + NAME_TEXT_OFFSET)


def read_node_path(m, addr):
	d = m.u64(addr)
	if d == 0:
		return ""
	def names(off):
		p, n = cow(m, d + off)
		return [read_name(m, p + 8 * i) for i in range(min(n, LIMIT))]
	path = "/".join(names(NODE_PATH_NAMES_OFFSET))
	if m.u8(d + NODE_PATH_ABSOLUTE_OFFSET):
		path = "/" + path
	return path + "".join(":" + s for s in names(NODE_PATH_SUBNAMES_OFFSET))


def items(count, show):
	shown = [show(i) for i in range(min(count, LIMIT))]
	if count > LIMIT:
		shown.append("...")
	return ", ".join(shown)


def read_packed_data(m, p, n, kind):
	size, show = PACKED[kind]
	return "%s(%d) [%s]" % (kind, n, items(n, lambda i: show(m, p + size * i)))


def read_packed(m, addr, kind):
	p, n = cow(m, addr + 8)
	return read_packed_data(m, p, n, kind)


def read_array(m, addr, depth):
	priv = m.u64(addr)
	if priv == 0:
		return "[]"
	p, n = cow(m, priv + ARRAY_DATA_OFFSET)
	if depth >= DEPTH:
		return "[...%d]" % n
	return "[" + items(n, lambda i: read_variant(m, p + VARIANT_SIZE * i, depth + 1)) + "]"


def read_dictionary(m, addr, depth):
	priv = m.u64(addr)
	if priv == 0:
		return "{}"
	n = m.u32(priv + DICT_SIZE_OFFSET)
	if depth >= DEPTH:
		return "{...%d}" % n
	shown = []
	e = m.u64(priv + DICT_HEAD_OFFSET)
	while e != 0 and len(shown) < min(n, LIMIT):
		k = read_variant(m, e + DICT_ELEMENT_KEY, depth + 1)
		v = read_variant(m, e + DICT_ELEMENT_VALUE, depth + 1)
		shown.append(k + ": " + v)
		e = m.u64(e)
	if n > LIMIT:
		shown.append("...")
	return "{" + ", ".join(shown) + "}"


def read_variant(m, addr, depth=0):
	tag = m.u32(addr)
	if tag >= len(VARIANT_TYPES):
		raise Unreadable()
	kind = VARIANT_TYPES[tag]
	d = addr + VARIANT_DATA_OFFSET
	if kind == "nil": return "null"
	if kind == "bool": return "true" if m.u8(d) else "false"
	if kind == "int": return str(m.i64(d))
	if kind == "float": return fmt_float(m.f64(d))
	if kind == "String": return quote(read_string(m, d))
	if kind == "StringName": return "&" + quote(read_name(m, d))
	if kind == "NodePath": return "^" + quote(read_node_path(m, d))
	if kind in VARIANT_VECTORS: return kind + vec(m, d, VARIANT_VECTORS[kind])
	if kind == "RID": return "RID(%d)" % m.u64(d)
	if kind == "Object":
		return "Object(id %d at 0x%x)" % (m.u64(d), m.u64(d + 8)) if m.u64(d + 8) else "Object(null)"
	if kind == "Array": return read_array(m, d, depth)
	if kind == "Dictionary": return read_dictionary(m, d, depth)
	if kind in PACKED:
		ref = m.u64(d)
		if ref == 0:
			return kind + "(0) []"
		p, n = cow(m, ref + PACKED_REF_DATA_OFFSET)
		return read_packed_data(m, p, n, kind)
	return kind


def show(m, kind, addr):
	"""The text for a value of godot type `kind` at `addr`."""
	try:
		if kind == "String": return quote(read_string(m, addr))
		if kind == "StringName": return "&" + quote(read_name(m, addr))
		if kind == "NodePath": return "^" + quote(read_node_path(m, addr))
		if kind == "Variant": return read_variant(m, addr)
		if kind == "Array": return read_array(m, addr, 0)
		if kind == "Dictionary": return read_dictionary(m, addr, 0)
		if kind in PACKED: return read_packed(m, addr, kind)
	except Exception as e:
		# A debugger shows whatever it is handed; the error's type says why this one is unreadable.
		return "<? %s>" % type(e).__name__
	return "<?>"


# gdb adapter: one printer for every matching type.
try:
	import gdb

	class GdbPrinter:
		def __init__(self, kind, val):
			self.kind, self.val = kind, val

		def to_string(self):
			inferior = gdb.selected_inferior()
			m = Memory(lambda a, n: bytes(inferior.read_memory(a, n)))
			return show(m, self.kind, int(self.val.address))

	def gdb_lookup(val):
		t = val.type.strip_typedefs()
		match = TYPE_NAME.match(t.name or t.tag or "")
		if match is None or val.address is None:
			return None
		return GdbPrinter(match.group(1), val)

	gdb.pretty_printers.append(gdb_lookup)
except ImportError:
	pass


# lldb adapter: a summary provider for every matching type.
def lldb_summary(valobj, _internal):
	import lldb
	# lldb also hands this a pointer to a matching type; it shows what it points at.
	if valobj.TypeIsPointerType():
		if valobj.GetValueAsUnsigned() == 0:
			return "null"
		valobj = valobj.Dereference()
	match = TYPE_NAME.match(valobj.GetType().GetUnqualifiedType().GetName())
	addr = valobj.GetLoadAddress()
	if match is None or addr == lldb.LLDB_INVALID_ADDRESS:
		return "<?>"
	process = valobj.GetProcess()

	def read(a, n):
		error = lldb.SBError()
		data = process.ReadMemory(a, n, error)
		if not error.Success():
			raise Unreadable()
		return data

	return show(Memory(read), match.group(1), addr)


def __lldb_init_module(debugger, _internal):
	debugger.HandleCommand(
		"type summary add -x '%s' -F %s.lldb_summary -w godot_odin" % (TYPE_NAME.pattern, __name__))
	debugger.HandleCommand("type category enable godot_odin")
