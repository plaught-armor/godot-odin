// Struct fields as engine properties, Odin enums as engine enums, and the per-type class lookup that
// lets a method take an instance of a registered class. Hand-written.
//
//	Def :: struct {
//		speed: f64 `range:"0,10,0.1" group:"Walk"`,
//		kind:  Kind,
//		steps: Array `array:"AudioStream"`,
//		cache: map[int]int `godot:"-"`,
//	}
//	c := godot.class(Def, "Def", "Resource")
//	godot.enumerate(c, "Kind", Kind)    // before any field or parameter of type Kind
//	godot.fields(c, &Def{speed = 2})     // `speed` and `kind` and `steps` as properties
package godot

import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:reflect"
import "core:strings"
import gde "../gdextension"

// How one registered field crosses: where it sits in the instance and as which Variant type. An
// INT or FLOAT field reads and writes its own width. Lives for the process.
@(private)
Field :: struct {
	// The property name, which the class's get and set hooks match by pointer.
	name:     ^StringName,
	offset:   uintptr,
	size:     int,
	type:     gde.VariantType,
	// INT: the Odin integer is unsigned (a bit_set is), so it widens with zeros.
	unsigned: bool,
	// OBJECT: the class tag a Variant write must match.
	tag:      rawptr,
	// ARRAY and DICTIONARY with a tag that types them: the element or value class, empty for a
	// builtin or Variant.
	array_of: ^StringName,
	// ARRAY with `array_of`: the element type, OBJECT for a class.
	// DICTIONARY with `array_of`: the value type, the same way; NIL for Variant.
	element:  gde.VariantType,
	// DICTIONARY with `array_of`: the key class (empty for a builtin key) and the key type.
	key_of:   ^StringName,
	key:      gde.VariantType,
	// OBJECT: the field's class is RefCounted or Object, so what it holds may be counted. A field of
	// any other class is held raw and never touched at store, create or free.
	counted:  bool,
	// OBJECT, a `Weak`: the field is the object's instance id, looked up at every read. Never counted.
	weak:     bool,
	// OBJECT of class Object, which holds counted objects and plain ones: bytes from the field to
	// its word behind the record, the plain object a property write put there. A plain object is not
	// held, so it may be freed by the time the field lets go of it, and is not asked what it is. 0
	// for every other field.
	plain:    uintptr,
	// OBJECT, tagged `godot:"new"`: the class each new instance constructs its own object of.
	fresh:    ^StringName,
	// OBJECT, tagged `class:"Name"`: the extension class a Variant write must be, which its class
	// tag cannot tell: an extension class's tag is its engine parent's.
	exact:    ^StringName,
	setter:   Setter,
	// HOOKED: runs the `on_set` hook on the record `self`, with the value before at `old`.
	hook:     proc(self, old: rawptr),
}

// What a write from the engine does to a field.
@(private)
Setter :: enum u8 {
	// Stores the value.
	STORE,
	// Stores the value, then runs the hook `on_set` gave.
	HOOKED,
	// Tagged `godot:"readonly"`: no setter, and the instance's `set` refuses it.
	NONE,
}

// A hook `on_set` gave, until `fields` registers the field it names.
@(private)
Set_Hook :: struct {
	field: string,
	run:   proc(self, old: rawptr),
}

// What create and free do to an instance beyond zeroing it: copy the defaults in, make every
// counted field a valid value of its own; at free, destroy them and release held objects.
@(private)
Layout :: struct {
	fields:   [dynamic]^Field,
	template: rawptr,
	// Some field needs work at create or free: an Array, Dictionary, counted builtin or counted
	// object. Without one, create only copies the template in and free does nothing.
	counted:  bool,
	// Bytes behind the record, for the `plain` words of its fields.
	extra:    uintptr,
	// `fields` again, open addressed by the name's handle, for the get and set hooks: a slot with
	// key 0 is empty (no field has the empty name). Length a power of two, at least twice the field
	// count, so a probe always ends at an empty slot; empty when the class has no fields.
	by_name:  []Name_Slot,
	// 64 minus log2 of len(by_name): the hash keeps the top bits of the product.
	shift:    u64,
	// Every `on_set` hook until `fields` takes them; empty from then on.
	hooks:    [dynamic]Set_Hook,
}

@(private)
Name_Slot :: struct {
	key:   u64,
	field: ^Field,
}

// The slot a name's handle starts probing at: Fibonacci hashing, whose top bits mix every bit of
// the handle, low alignment zeros included.
@(private)
name_slot :: #force_inline proc "contextless" (key, shift: u64) -> u64 {
	return (key * 0x9E3779B97F4A7C15) >> shift
}

// Rebuilds `l.by_name` from every field in `l.fields`, so a second `fields` call on one class
// indexes the fields of both.
@(private)
index_fields :: proc(l: ^Layout) {
	delete(l.by_name)
	size := 2
	shift := u64(63)
	for size < 2 * len(l.fields) {
		size *= 2
		shift -= 1
	}
	l.by_name = make([]Name_Slot, size)
	l.shift = shift
	mask := u64(size - 1)
	for f in l.fields {
		key := transmute(u64)f.name^._opaque
		assert(key != 0, "godot_odin: a field with the empty name")
		i := name_slot(key, shift)
		for l.by_name[i].key != 0 {
			assert(l.by_name[i].key != key, "godot_odin: two fields with one name")
			i = (i + 1) & mask
		}
		l.by_name[i] = {key, f}
	}
}

// The field registered under `name`, or nil. A probe visits at most every slot; the table is never
// full, so it stops at an empty one before that.
@(private)
field_named :: #force_inline proc "contextless" (l: ^Layout, name: StringName) -> ^Field {
	n := u64(len(l.by_name))
	if n == 0 { return nil }
	key := transmute(u64)name._opaque
	mask := n - 1
	i := name_slot(key, l.shift)
	for _ in 0 ..< n {
		s := l.by_name[i]
		if s.key == key { return s.field }
		if s.key == 0 { return nil }
		i = (i + 1) & mask
	}
	return nil
}

// The "Class.Enum" name each enumerated Odin enum crosses as, set by `enumerate`.
@(private)
enum_names: map[typeid]^StringName

// The bitfield name ("Class.Flags") `enumerate_flags` gave each enum, for `bit_set`s of it.
@(private)
flag_names: map[typeid]^StringName
@(private)
nil_variant: Variant

// The class registered for instance struct `T`, nil until `class` registers it.
@(private)
class_slot :: proc "contextless" ($T: typeid) -> ^rawptr {
	@(static) c: rawptr
	return &c
}

// The instance struct behind `obj` when it belongs to the registered class `c`, else nil.
@(private)
instance_raw :: proc "contextless" (obj: rawptr, c: rawptr) -> rawptr {
	if obj == nil || c == nil { return nil }
	h: ^Header
	// Written once, from 0 to its final value, and read for that value alone: relaxed is enough.
	slot := intrinsics.atomic_load_explicit(&instance_slot, .Relaxed)
	// The class's record, which its first instance after the probe stores. Before that, every
	// instance of the class was made off the main thread ahead of the probe and carries an instance
	// binding too.
	ext := slot != 0 ? intrinsics.atomic_load_explicit((^rawptr)(c), .Relaxed) : nil
	if ext != nil {
		// The class record beside the instance is this class's only when the object is one.
		if (^rawptr)(uintptr(obj) + slot - size_of(rawptr))^ != ext { return nil }
		h = (^^Header)(uintptr(obj) + slot)^
	} else {
		h = (^Header)(gde.object_get_instance_binding(gde.ObjectPtr(obj), library, nil))
	}
	if h == nil || h.class != c { return nil }
	return rawptr(uintptr(h) + HEADER)
}

// Registers each value of enum `E` as an integer constant of `c` in enum `name`, read from
// GDScript as `Class.name.VALUE`. Fields and parameters of type `E` then cross as that enum, so
// `enumerate` runs before `fields` or `method` meets `E`.
enumerate :: proc(c: ^Class($T), name: cstring, $E: typeid) where intrinsics.type_is_enum(E) {
	context.allocator = ctx.allocator
	enum_sn: StringName
	gde.string_name_new_with_utf8_chars(&enum_sn, name)
	for f in reflect.enum_fields_zipped(E) {
		value_sn := name_of(f.name)
		gde.classdb_register_extension_class_integer_constant(library, &c.name, &enum_sn, &value_sn, gde.Int(f.value), 0)
		destroy[.STRING_NAME](&value_sn)
	}
	destroy[.STRING_NAME](&enum_sn)
	qualified := new(StringName)
	qualified^ = name_of(fmt.tprintf("%s.%s", c.title, name))
	append(&owned, qualified)
	enum_names[E] = qualified
}

// Registers each value `v` of enum `E` as the bitfield constant `1 << v` of `c` in `name`, read from
// GDScript as `Class.name.VALUE`, and makes a `bit_set[E]` field or parameter cross as that
// bitfield: an integer of those bits, a flags checklist in the inspector. `E`'s values run from 0,
// below 64. Runs before `fields` or `method` meets `bit_set[E]`.
enumerate_flags :: proc(c: ^Class($T), name: cstring, $E: typeid) where intrinsics.type_is_enum(E) {
	context.allocator = ctx.allocator
	enum_sn: StringName
	gde.string_name_new_with_utf8_chars(&enum_sn, name)
	lowest := max(i64)
	for f in reflect.enum_fields_zipped(E) {
		v := i64(f.value)
		assert(v >= 0 && v < 64, "godot_odin: a flag's value is its bit, from 0 to 63")
		lowest = min(lowest, v)
		value_sn := name_of(f.name)
		gde.classdb_register_extension_class_integer_constant(library, &c.name, &enum_sn, &value_sn, gde.Int(1) << uint(v), 1)
		destroy[.STRING_NAME](&value_sn)
	}
	assert(lowest == 0, "godot_odin: a flags enum starts at 0, so bit_set bit k is value k")
	destroy[.STRING_NAME](&enum_sn)
	qualified := new(StringName)
	qualified^ = name_of(fmt.tprintf("%s.%s", c.title, name))
	append(&owned, qualified)
	flag_names[E] = qualified
}

// Makes fields and parameters of enum `E` cross as `qualified` ("Class.Enum"), an enum a script
// class declares, registering no constant: `E` must hold the script enum's values, in its order.
mirror :: proc($E: typeid, qualified: string) where intrinsics.type_is_enum(E) {
	context.allocator = ctx.allocator
	name := new(StringName)
	name^ = name_of(qualified)
	append(&owned, name)
	enum_names[E] = name
}

// Registers `value` as an integer constant of `c` outside any enum, read from GDScript as
// `Class.name`. The engine has no float constants for an extension class.
constant :: proc(c: ^Class($T), name: string, value: i64) {
	value_sn := name_of(name)
	gde.classdb_register_extension_class_integer_constant(library, &c.name, &empty_name, &value_sn, gde.Int(value), 0)
	destroy[.STRING_NAME](&value_sn)
}

// Registers every field of `T` as a property with a `get_<field>` and `set_<field>` method (see
// `accessor_names`), in field order, and makes `template` (copied) the value each new instance starts as. Tags on a
// field: `godot:"-"` leaves it to Odin (not a property, never initialised or destroyed);
// `onready:"Path"` fills an engine class or `^T` field with the node at the path before `_ready`
// (see ready.odin), and is not a property either;
// `range:"min,max,step"` and `hint:"kind"` or `hint:"kind:text"` set its inspector hint, each kind
// named as its GDScript `@export_*` annotation (see `hint_kinds`); `category:"Name"`, `group:"Name"`
// and `subgroup:"Name"` open a category or group before it; `godot:"storage"` saves it without
// showing it in the inspector; `godot:"readonly"` registers its getter alone, shown greyed in the
// inspector and not saved, for a value the instance's own code keeps (a count, a state); `array:"Class"` types an Array field's elements to that
// class, or to the builtin it names (`array:"PackedInt32Array"`);
// `dict:"Key,Value"` types a Dictionary field's keys and values, each a builtin, a class or `Variant`;
// `class:"Name"` types an Object field to an extension class, read back through `instance_of`;
// `godot:"new"` gives each instance a new object of a RefCounted field's class, released at free;
// the property is not saved and not shown in the inspector.
// Array and Dictionary fields always start empty: the template's must be zero, as must a new one's.
// A transform, Basis, Quaternion, Projection or Color left all zeros in the template, or with no
// template, starts as GDScript's own default: identity, or opaque black (see `script_default`).
// A `bit_set` of an enum crosses as an integer of its bits, a flags checklist in the inspector.
fields :: proc(c: ^Class($T), template: ^T = nil) {
	context.allocator = ctx.allocator
	if template != nil {
		t := new(T)
		t^ = template^
		c.layout.template = t
	}
	for sf in reflect.struct_fields_zipped(T) {
		if reflect.struct_tag_get(sf.tag, "godot") == "-" { continue }
		// A node `ready` fills, not a property.
		if _, onready := reflect.struct_tag_lookup(sf.tag, "onready"); onready { continue }
		f := new(Field)
		f^ = field_of(sf)
		if reflect.struct_tag_get(sf.tag, "godot") == "new" {
			assert(f.type == .OBJECT && f.counted, "godot_odin: a new tag on a field that is not a RefCounted object")
			assert(template == nil || is_zero(rawptr(uintptr(template) + sf.offset), f.size), "godot_odin: a new field's default must be zero")
			f.fresh = new(StringName)
			f.fresh^ = name_of(sf.type.variant.(^runtime.Type_Info_Named).name)
			append(&owned, f.fresh)
		}
		if f.type == .ARRAY || f.type == .DICTIONARY {
			assert(template == nil || is_zero(rawptr(uintptr(template) + sf.offset), f.size), "godot_odin: an Array or Dictionary default must be zero")
		}
		if template != nil {
			// The layout keeps its own copy of each counted default; the caller destroys theirs.
			at := rawptr(uintptr(c.layout.template) + sf.offset)
			if counted(f.type) && f.type != .ARRAY && f.type != .DICTIONARY {
				src := [1]gde.ConstTypePtr{rawptr(uintptr(template) + sf.offset)}
				copy_from[f.type](at, &src[0])
			} else if f.type == .OBJECT && f.counted {
				if rc := counted_object((^rawptr)(at)^); rc != nil { ref_counted_reference(rc) }
			}
		}
		if template == nil || is_zero(rawptr(uintptr(template) + sf.offset), f.size) {
			start: Projection // the largest of them
			if script_default(&start, f.type) {
				if c.layout.template == nil { c.layout.template = new(T) }
				intrinsics.mem_copy(rawptr(uintptr(c.layout.template) + sf.offset), &start, f.size)
			}
		}
		if counted(f.type) || (f.type == .OBJECT && f.counted) { c.layout.counted = true }
		if f.type == .OBJECT && !f.weak && object_class(sf) == "Object" {
			// The words start at the first aligned byte behind the record.
			if c.layout.extra == 0 { c.layout.extra = uintptr(-size_of(T) & (size_of(rawptr) - 1)) }
			f.plain = size_of(T) + c.layout.extra - f.offset
			c.layout.extra += size_of(rawptr)
		}
		append(&c.layout.fields, f)
		if g, ok := reflect.struct_tag_lookup(sf.tag, "category"); ok { open_category(&c.name, g) }
		if g, ok := reflect.struct_tag_lookup(sf.tag, "group"); ok { open_group(&c.name, g, false) }
		if g, ok := reflect.struct_tag_lookup(sf.tag, "subgroup"); ok { open_group(&c.name, g, true) }
		f.hook = take_hook(&c.layout, sf.name)
		register_field(&c.name, sf, f)
	}
	index_fields(&c.layout)
	if len(c.layout.hooks) > 0 { fmt.panicf("godot_odin: on_set of %s.%s, a field that is not a property", c.title, c.layout.hooks[0].field) }
	delete(c.layout.hooks)
	c.layout.hooks = nil
}

// Runs `hook` each time the engine has set the property `field`, a field of `T`: a script's
// assignment, the inspector, a tween, a scene as it loads, `duplicate`. This is the `set` of a
// GDScript property, called with the value already stored. The hook may change it once more, as in
// `self.health = clamp(self.health, 0, 100)`, and `old` is the value before, for a hook that acts on
// a change alone or lets go of what it had. `old` is the field's to release: what it holds lives until
// the hook returns. A write from Odin runs no hook, nor does the default a new instance starts with.
// Call it before `fields`.
on_set :: proc(c: ^Class($T), $field: string, $hook: $P) where intrinsics.type_is_proc(P) {
	#assert(intrinsics.type_has_field(T, field), "on_set: the class's struct has no field of this name")
	#assert(P == proc(self: ^T, old: intrinsics.type_field_type(T, field)), "on_set: the hook takes (self: ^T, old: the field's type) and returns nothing")
	context.allocator = ctx.allocator
	fmt.assertf(len(c.layout.fields) == 0, "godot_odin: on_set of %s.%s after fields; call it before", c.title, field)
	for h in c.layout.hooks { fmt.assertf(h.field != field, "godot_odin: two on_set hooks of %s.%s", c.title, field) }
	run :: proc(self, old: rawptr) {
		hook((^T)(self), (^intrinsics.type_field_type(T, field))(old)^)
	}
	append(&c.layout.hooks, Set_Hook{field, run})
}

// Takes the hook `on_set` gave the field `name` off the list; nil when there is none.
@(private)
take_hook :: proc(l: ^Layout, name: string) -> proc(self, old: rawptr) {
	for h, i in l.hooks {
		if h.field != name { continue }
		unordered_remove(&l.hooks, i)
		return h.run
	}
	return nil
}

// GDScript's value for a type where that is not all zeros, written to `at`: all zeros is a transform
// that flattens everything to a point, or a color nobody sees. False, with nothing written, for
// every other type.
@(private)
script_default :: proc(at: rawptr, type: gde.VariantType) -> bool {
	#partial switch type {
	case .TRANSFORM2D: (^Transform2D)(at)^ = transform2d_new_default()
	case .TRANSFORM3D: (^Transform3D)(at)^ = transform3d_new_default()
	case .BASIS: (^Basis)(at)^ = basis_new_default()
	case .QUATERNION: (^Quaternion)(at)^ = quaternion_new_default()
	case .PROJECTION: (^Projection)(at)^ = projection_new_default()
	case .COLOR: (^Color)(at)^ = color_new_default()
	case: return false
	}
	return true
}

@(private)
is_zero :: proc "contextless" (p: rawptr, size: int) -> bool {
	for b in ([^]u8)(p)[:size] { if b != 0 { return false } }
	return true
}


// Opens an inspector group or subgroup from its tag, "Name" or "Name,prefix_". As in GDScript, the
// inspector then leaves the prefix off the fields' labels and closes the group at a field without it.
@(private)
open_group :: proc(class: ^StringName, tag: string, sub: bool) {
	name, prefix := tag, ""
	if comma := strings.last_index_byte(tag, ','); comma >= 0 {
		name, prefix = tag[:comma], tag[comma + 1:]
		for c in transmute([]u8)prefix {
			switch c {
			case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '_':
			case: fmt.panicf("godot_odin: group \"%s\": what follows the last comma is the fields' prefix, a part of their names; end a name that has a comma with one more", tag)
			}
		}
	}
	group, start := string_of(name), string_of(prefix)
	if sub {
		gde.classdb_register_extension_class_property_subgroup(library, class, &group, &start)
	} else {
		gde.classdb_register_extension_class_property_group(library, class, &group, &start)
	}
	destroy[.STRING](&group)
	destroy[.STRING](&start)
}

// Opens an inspector category, GDScript's `@export_category`: a property with no accessors that
// the inspector draws as a header over the fields after it.
@(private)
open_category :: proc(class: ^StringName, name: string) {
	name_sn := name_of(name)
	info := gde.PropertyInfo {
		type_       = .NIL,
		name        = &name_sn,
		class_name  = &empty_name,
		hint_string = &empty_string,
		usage       = u32(PropertyUsageFlags_PROPERTY_USAGE_CATEGORY),
	}
	gde.classdb_register_extension_class_property(library, class, &info, &empty_name, &empty_name)
	destroy[.STRING_NAME](&name_sn)
}

// The Variant type a field crosses as, from its Odin type.
@(private)
field_of :: proc(sf: reflect.Struct_Field) -> (f: Field) {
	f.offset = sf.offset
	f.size = sf.type.size
	f.type = builtin_type(sf.type.id)
	if f.type != .VARIANT_MAX { return }
	held: ^runtime.Type_Info
	held, f.weak = object_type(sf.type)
	#partial switch info in runtime.type_info_base(held).variant {
	case ^runtime.Type_Info_Boolean:
		f.type = .BOOL
	case ^runtime.Type_Info_Integer:
		f.type = .INT
		f.unsigned = !info.signed
	case ^runtime.Type_Info_Enum:
		f.type = .INT
	case ^runtime.Type_Info_Bit_Set:
		assert(info.lower == 0, "godot_odin: a bit_set field's enum starts at 0")
		f.type = .INT
		f.unsigned = true
	case ^runtime.Type_Info_Float:
		f.type = .FLOAT
	case ^runtime.Type_Info_Pointer:
		_, ok := held.variant.(^runtime.Type_Info_Named)
		assert(ok && info.elem == nil, "godot_odin: a pointer field must be an engine class")
		f.type = .OBJECT
		class_text := object_class(sf)
		class_sn := name_of(class_text)
		f.tag = gde.classdb_get_class_tag(&class_sn)
		counted_sn := name_of("RefCounted")
		f.counted = class_text == "Object" || class_db_is_parent_class(class_db_singleton(), class_sn, counted_sn)
		if f.weak {
			fmt.assertf(!f.counted || class_text == "Object", "godot_odin: field %s: a Weak of a RefCounted class, which nothing would keep alive; use a plain %s field, or tag it godot:\"-\"", sf.name, class_text)
			f.counted = false
		}
		if c, tagged := reflect.struct_tag_lookup(sf.tag, "class"); tagged {
			f.exact = new(StringName)
			f.exact^ = name_of(c)
			append(&owned, f.exact)
		}
		destroy[.STRING_NAME](&counted_sn)
		destroy[.STRING_NAME](&class_sn)
	case:
		fmt.panicf("godot_odin: field %s has no Variant type; tag it godot:\"-\" (a TypedArray or TypedDictionary field is an Array or Dictionary with the array or dict tag)", sf.name)
	}
	assert(f.type != .INT || f.size == 1 || f.size == 2 || f.size == 4 || f.size == 8)
	assert(f.type != .FLOAT || f.size == 4 || f.size == 8)
	return
}

// The class an object field holds: its `class:"Name"` tag, else the engine class it is typed as.
@(private)
object_class :: proc(sf: reflect.Struct_Field) -> string {
	type, _ := object_type(sf.type)
	if c, ok := reflect.struct_tag_lookup(sf.tag, "class"); ok {
		assert(type.id == typeid_of(Object), "godot_odin: a class tag on a field that is not an Object")
		return c
	}
	return type.variant.(^runtime.Type_Info_Named).name
}

// The type whose object a field of type `type` holds: `T` for a `Weak(T)`, else `type` itself.
@(private)
object_type :: proc(type: ^runtime.Type_Info) -> (held: ^runtime.Type_Info, weak: bool) {
	info, is_struct := runtime.type_info_base(type).variant.(^runtime.Type_Info_Struct)
	if !is_struct || info.field_count != 2 || info.types[0].id != typeid_of(Weak_Id) { return type, false }
	return info.types[1].variant.(^runtime.Type_Info_Array).elem, true
}

// The Variant type of a builtin struct type `id`, VARIANT_MAX for any other type. The runtime twin
// of `variant_type` for the builtins.
@(private)
builtin_type :: proc "contextless" (id: typeid) -> gde.VariantType {
	switch id {
	case String: return .STRING
	case Vector2: return .VECTOR2
	case Vector2i: return .VECTOR2I
	case Rect2: return .RECT2
	case Rect2i: return .RECT2I
	case Vector3: return .VECTOR3
	case Vector3i: return .VECTOR3I
	case Transform2D: return .TRANSFORM2D
	case Vector4: return .VECTOR4
	case Vector4i: return .VECTOR4I
	case Plane: return .PLANE
	case Quaternion: return .QUATERNION
	case AABB: return .AABB
	case Basis: return .BASIS
	case Transform3D: return .TRANSFORM3D
	case Projection: return .PROJECTION
	case Color: return .COLOR
	case StringName: return .STRING_NAME
	case NodePath: return .NODE_PATH
	case RID: return .RID
	case Callable: return .CALLABLE
	case Signal: return .SIGNAL
	case Dictionary: return .DICTIONARY
	case Array: return .ARRAY
	case PackedByteArray: return .PACKED_BYTE_ARRAY
	case PackedInt32Array: return .PACKED_INT32_ARRAY
	case PackedInt64Array: return .PACKED_INT64_ARRAY
	case PackedFloat32Array: return .PACKED_FLOAT32_ARRAY
	case PackedFloat64Array: return .PACKED_FLOAT64_ARRAY
	case PackedStringArray: return .PACKED_STRING_ARRAY
	case PackedVector2Array: return .PACKED_VECTOR2_ARRAY
	case PackedVector3Array: return .PACKED_VECTOR3_ARRAY
	case PackedColorArray: return .PACKED_COLOR_ARRAY
	case PackedVector4Array: return .PACKED_VECTOR4_ARRAY
	}
	return .VARIANT_MAX
}

// The getter and setter names of field `field` on `class`: `get_<field>` and `set_<field>`, or
// `_get_<field>` and `_set_<field>` when an inherited method already takes either name (a
// Resource's `name` field meets `Resource.get_name`). The caller destroys both.
@(private)
accessor_names :: proc(class: StringName, field: string) -> (get_sn, set_sn: StringName) {
	db := class_db_singleton()
	get_sn = name_of(fmt.tprintf("get_%s", field))
	set_sn = name_of(fmt.tprintf("set_%s", field))
	if !class_db_class_has_method(db, class, get_sn, false) && !class_db_class_has_method(db, class, set_sn, false) { return }
	destroy[.STRING_NAME](&get_sn)
	destroy[.STRING_NAME](&set_sn)
	get_sn = name_of(fmt.tprintf("_get_%s", field))
	set_sn = name_of(fmt.tprintf("_set_%s", field))
	taken := class_db_class_has_method(db, class, get_sn, false) || class_db_class_has_method(db, class, set_sn, false)
	assert(!taken, "godot_odin: a field's accessor names are both taken by inherited methods")
	return
}

// Registers field `sf`, crossing as `f`, as a property of `class` with its getter and setter.
@(private)
register_field :: proc(class: ^StringName, sf: reflect.Struct_Field, f: ^Field) {
	prop_sn := new(StringName)
	prop_sn^ = name_of(sf.name)
	append(&owned, prop_sn)
	f.name = prop_sn
	info := gde.PropertyInfo {
		type_       = f.type,
		name        = prop_sn,
		class_name  = &empty_name,
		hint_string = &empty_string,
		usage       = u32(PropertyUsageFlags_PROPERTY_USAGE_DEFAULT),
	}
	check_tags(sf, f.type)
	hint_text := ""
	// What the getter and the setter state of a container's elements, by name, where the property
	// states them as a TYPE_STRING.
	typed_hint := PropertyHint.PROPERTY_HINT_NONE
	typed_text := ""
	// Whether a file can hold the field: what GDScript lets a class export.
	savable := true
	if a, has_array := reflect.struct_tag_lookup(sf.tag, "array"); has_array {
		f.element, f.array_of = element_type(sf.name, a)
		assert(f.element != .NIL, "godot_odin: an array tag of Variant; an Array field with no tag holds any value")
		info.hint = u32(PropertyHint.PROPERTY_HINT_TYPE_STRING)
		hint_text = elements_hint(sf, f.element) or_else element_hint(f.element, f.array_of, a)
		typed_hint, typed_text = .PROPERTY_HINT_ARRAY_TYPE, a
		savable = can_save(class^, f.element, f.array_of^)
	} else if element := packed_element(f.type); element != .NIL {
		info.hint = u32(PropertyHint.PROPERTY_HINT_TYPE_STRING)
		hint_text = elements_hint(sf, element) or_else element_hint(element, &empty_name, "")
	} else if hint, text := tag_hint(sf, f.type); hint != 0 {
		info.hint, hint_text = hint, text
		// A tool button is a Callable the inspector calls, not a value to save.
		if info.hint == u32(PropertyHint.PROPERTY_HINT_TOOL_BUTTON) { info.usage = u32(PropertyUsageFlags_PROPERTY_USAGE_EDITOR) }
	} else if f.type == .OBJECT {
		class_text := object_class(sf)
		class_sn := new(StringName)
		class_sn^ = name_of(class_text)
		if f.exact != nil { check_class(sf.name, class_sn^, class_text) }
		if picker := class_picker(class_sn^); picker != .PROPERTY_HINT_NONE {
			info.hint = u32(picker)
			hint_text = class_text
		}
		savable = can_save(class^, .OBJECT, class_sn^)
		append(&owned, class_sn)
		info.class_name = class_sn
	} else if d, has_dict := reflect.struct_tag_lookup(sf.tag, "dict"); has_dict {
		comma := strings.index_byte(d, ',')
		assert(comma > 0, "godot_odin: a dict tag is \"Key,Value\"")
		key_text := strings.trim_space(d[:comma])
		value_text := strings.trim_space(d[comma + 1:])
		f.key, f.key_of = element_type(sf.name, key_text)
		f.element, f.array_of = element_type(sf.name, value_text)
		info.hint = u32(PropertyHint.PROPERTY_HINT_TYPE_STRING)
		hint_text = fmt.tprintf("%s;%s", element_hint(f.key, f.key_of, key_text), element_hint(f.element, f.array_of, value_text))
		typed_hint, typed_text = .PROPERTY_HINT_DICTIONARY_TYPE, fmt.tprintf("%s;%s", key_text, value_text)
		savable = can_save(class^, f.key, f.key_of^) && can_save(class^, f.element, f.array_of^)
	} else if set, is_set := runtime.type_info_base(sf.type).variant.(^runtime.Type_Info_Bit_Set); is_set {
		info.hint = u32(PropertyHint.PROPERTY_HINT_FLAGS)
		hint_text = enum_hint(set.elem.id, flags = true)
		if qualified, named := flag_names[set.elem.id]; named {
			info.class_name = qualified
			info.usage |= u32(PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_BITFIELD)
		}
	} else if _, is_enum := runtime.type_info_base(sf.type).variant.(^runtime.Type_Info_Enum); is_enum {
		info.hint = u32(PropertyHint.PROPERTY_HINT_ENUM)
		hint_text = enum_hint(sf.type.id)
		if qualified, has_qualified := enum_names[sf.type.id]; has_qualified {
			info.class_name = qualified
			info.usage |= u32(PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_ENUM)
		}
	}
	hint_string := new(String)
	hint_string^ = string_of(hint_text)
	info.hint_string = hint_string

	get_sn, set_sn := accessor_names(class^, sf.name)
	meta := field_meta(f)
	// The inspector and a saved scene read the property: only a TYPE_STRING tells them that a
	// container's elements are nodes, to pick in the tree and to save as paths. GDScript's analyzer
	// types the property from its getter, and reads a container's elements from ARRAY_TYPE and
	// DICTIONARY_TYPE alone. So each states what GDScript states there: an export, or a method.
	ret_info := info
	ret_info.name = &empty_name
	typed_string := string_of(typed_text)
	if info.hint == u32(PropertyHint.PROPERTY_HINT_TYPE_STRING) {
		ret_info.hint = u32(typed_hint)
		ret_info.hint_string = &typed_string
	}
	arg_name := name_of("value")
	arg_info := ret_info
	arg_info.name = &arg_name
	getter := gde.ClassMethodInfo {
		name                  = &get_sn,
		method_userdata       = f,
		call_func             = field_get_call,
		ptrcall_func          = field_get_ptr,
		method_flags          = u32(gde.FLAG_NORMAL | gde.FLAG_CONST),
		has_return_value      = 1,
		return_value_info     = &ret_info,
		return_value_metadata = meta,
	}
	setter := gde.ClassMethodInfo {
		name               = &set_sn,
		method_userdata    = f,
		call_func          = field_set_call if f.hook == nil else field_set_hooked_call,
		ptrcall_func       = field_set_ptr if f.hook == nil else field_set_hooked_ptr,
		method_flags       = u32(gde.FLAG_NORMAL),
		argument_count     = 1,
		arguments_info     = &arg_info,
		arguments_metadata = &meta,
	}
	// `hint:"custom:..."` is on the property alone: the getter and the setter keep the field's own type.
	custom_string: String
	if hint, text, custom := custom_hint(sf); custom {
		custom_string = string_of(text)
		info.hint = u32(hint)
		info.hint_string = &custom_string
	}
	// What a file cannot hold is neither saved nor shown. Saved, a node would go into the file as a copy
	// that nothing frees at load. Scripts still read and write it, and a tag below can say otherwise.
	if !savable { info.usage = u32(PropertyUsageFlags_PROPERTY_USAGE_NONE) }
	// Whatever a tag below leaves of the usage, an enum stays an enum and a bit_set a bitfield.
	names := info.usage & u32(PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_ENUM | PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_BITFIELD)
	// `godot:"readonly"`: no setter, so a script's assignment fails and `set` leaves the value. It is
	// shown, not saved: a saved value would be refused at load for want of a setter.
	if reflect.struct_tag_get(sf.tag, "godot") == "readonly" {
		fmt.assertf(f.hook == nil, "godot_odin: on_set of field %s, which is readonly", sf.name)
		f.setter = .NONE
	} else if f.hook != nil {
		f.setter = .HOOKED
	}
	gde.classdb_register_extension_class_method(library, class, &getter)
	if f.setter == .NONE {
		destroy[.STRING_NAME](&set_sn)
		set_sn = name_of("")
		info.usage = u32(PropertyUsageFlags_PROPERTY_USAGE_EDITOR | PropertyUsageFlags_PROPERTY_USAGE_READ_ONLY) | names
	} else {
		gde.classdb_register_extension_class_method(library, class, &setter)
	}
	// A `godot:"new"` field holds an object of the instance's own. Stored or shown in the inspector,
	// the engine would take that object as the property's default and warn of an instantiated
	// default, so the property is neither. Scripts still read and write it.
	if f.fresh != nil { info.usage = u32(PropertyUsageFlags_PROPERTY_USAGE_NONE) }
	// `godot:"storage"`, GDScript's `@export_storage`: saved with the object, not shown in the inspector.
	if reflect.struct_tag_get(sf.tag, "godot") == "storage" { info.usage = u32(PropertyUsageFlags_PROPERTY_USAGE_STORAGE) | names }
	if u, ok := reflect.struct_tag_lookup(sf.tag, "usage"); ok { info.usage = usage_of(sf.name, u) | names }
	gde.classdb_register_extension_class_property(library, class, &info, &set_sn, &get_sn)
	destroy[.STRING_NAME](&get_sn)
	destroy[.STRING_NAME](&set_sn)
	destroy[.STRING_NAME](&arg_name)
	destroy[.STRING](&typed_string)
	destroy[.STRING](&custom_string)
	destroy[.STRING](hint_string)
	free(hint_string)
}

// The types the inspector reads a range on (editor_properties.cpp, get_editor_for_property).
@(private)
RANGE_TYPES :: bit_set[gde.VariantType]{
	.INT, .FLOAT, .VECTOR2, .VECTOR2I, .VECTOR3, .VECTOR3I, .VECTOR4, .VECTOR4I, .RECT2, .RECT2I,
	.TRANSFORM2D, .PLANE, .QUATERNION, .AABB, .BASIS, .TRANSFORM3D, .PROJECTION,
}

// Refuses field `sf`, crossing as `type`, whose tags do not fit it or each other. A property has one
// hint, so a second tag for it would be dropped unseen: a `range` or `hint` goes with an `array` tag
// only as its elements' hint, and a `custom` hint, which replaces all others, with any type.
@(private)
check_tags :: proc(sf: reflect.Struct_Field, type: gde.VariantType) {
	_, range := reflect.struct_tag_lookup(sf.tag, "range")
	_, hint := reflect.struct_tag_lookup(sf.tag, "hint")
	_, array := reflect.struct_tag_lookup(sf.tag, "array")
	_, dict := reflect.struct_tag_lookup(sf.tag, "dict")
	_, usage := reflect.struct_tag_lookup(sf.tag, "usage")
	_, _, custom := custom_hint(sf)
	if array { fmt.assertf(type == .ARRAY, "godot_odin: field %s: an array tag on a field that is not an Array", sf.name) }
	if dict { fmt.assertf(type == .DICTIONARY, "godot_odin: field %s: a dict tag on a field that is not a Dictionary", sf.name) }
	fmt.assertf(!range || !hint, "godot_odin: field %s: a range tag beside a hint tag; a property has one hint", sf.name)
	fmt.assertf(!dict || !range && (!hint || custom), "godot_odin: field %s: a range or hint tag beside a dict tag; only an Array's elements take one", sf.name)
	if usage {
		switch reflect.struct_tag_get(sf.tag, "godot") {
		case "storage", "readonly", "new": fmt.panicf("godot_odin: field %s: a usage tag beside a godot tag that sets the usage", sf.name)
		}
	}
}

// The engine hint and hint text of field `sf`'s `range` or `hint` tag, on a value of Variant type
// `type`: the field's own, or an element's. Zero when it has neither, or a `custom` hint. A range on
// an enum or a bit_set would drop its names.
@(private)
tag_hint :: proc(sf: reflect.Struct_Field, type: gde.VariantType) -> (hint: u32, text: string) {
	if r, ok := reflect.struct_tag_lookup(sf.tag, "range"); ok {
		#partial switch _ in runtime.type_info_base(sf.type).variant {
		case ^runtime.Type_Info_Enum, ^runtime.Type_Info_Bit_Set:
			fmt.panicf("godot_odin: field %s: a range on an enum or a bit_set, whose hint is its names", sf.name)
		}
		fmt.assertf(type in RANGE_TYPES, "godot_odin: field %s: a range does not fit a value of type %v", sf.name, type)
		return u32(PropertyHint.PROPERTY_HINT_RANGE), r
	}
	h, ok := reflect.struct_tag_lookup(sf.tag, "hint")
	if _, _, custom := custom_hint(sf); !ok || custom { return }
	return field_hint(sf.name, type, h)
}

// The TYPE_STRING hint of a container whose elements, of Variant type `element`, take field `sf`'s
// `range` or `hint` tag, as GDScript states `@export_range(0, 10) var a: Array[int]`: "2/1:0,10".
// False when it has neither.
@(private)
elements_hint :: proc(sf: reflect.Struct_Field, element: gde.VariantType) -> (string, bool) {
	hint, text := tag_hint(sf, element)
	if hint == 0 { return "", false }
	fmt.assertf(hint != u32(PropertyHint.PROPERTY_HINT_TOOL_BUTTON), "godot_odin: field %s: a tool button is a field of its own, not an element", sf.name)
	return fmt.tprintf("%d/%d:%s", int(element), hint, text), true
}

// The hint of field `sf` tagged `hint:"custom:PROPERTY_HINT_NAME:text"`, GDScript's `@export_custom`:
// any hint of the engine's, with any text, unchecked. False for any other field.
@(private)
custom_hint :: proc(sf: reflect.Struct_Field) -> (hint: PropertyHint, text: string, ok: bool) {
	kind, _, rest := strings.partition(reflect.struct_tag_get(sf.tag, "hint"), ":")
	if kind != "custom" { return }
	name: string
	name, _, text = strings.partition(rest, ":")
	hint, ok = reflect.enum_from_name(PropertyHint, name)
	fmt.assertf(ok, "godot_odin: field %s: no property hint %s", sf.name, name)
	return
}

@(private)
usage_names := [?]struct { name: string, flag: PropertyUsageFlags } {
	{"PROPERTY_USAGE_NONE", PropertyUsageFlags_PROPERTY_USAGE_NONE},
	{"PROPERTY_USAGE_STORAGE", PropertyUsageFlags_PROPERTY_USAGE_STORAGE},
	{"PROPERTY_USAGE_EDITOR", PropertyUsageFlags_PROPERTY_USAGE_EDITOR},
	{"PROPERTY_USAGE_INTERNAL", PropertyUsageFlags_PROPERTY_USAGE_INTERNAL},
	{"PROPERTY_USAGE_CHECKABLE", PropertyUsageFlags_PROPERTY_USAGE_CHECKABLE},
	{"PROPERTY_USAGE_CHECKED", PropertyUsageFlags_PROPERTY_USAGE_CHECKED},
	{"PROPERTY_USAGE_GROUP", PropertyUsageFlags_PROPERTY_USAGE_GROUP},
	{"PROPERTY_USAGE_CATEGORY", PropertyUsageFlags_PROPERTY_USAGE_CATEGORY},
	{"PROPERTY_USAGE_SUBGROUP", PropertyUsageFlags_PROPERTY_USAGE_SUBGROUP},
	{"PROPERTY_USAGE_CLASS_IS_BITFIELD", PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_BITFIELD},
	{"PROPERTY_USAGE_NO_INSTANCE_STATE", PropertyUsageFlags_PROPERTY_USAGE_NO_INSTANCE_STATE},
	{"PROPERTY_USAGE_RESTART_IF_CHANGED", PropertyUsageFlags_PROPERTY_USAGE_RESTART_IF_CHANGED},
	{"PROPERTY_USAGE_SCRIPT_VARIABLE", PropertyUsageFlags_PROPERTY_USAGE_SCRIPT_VARIABLE},
	{"PROPERTY_USAGE_STORE_IF_NULL", PropertyUsageFlags_PROPERTY_USAGE_STORE_IF_NULL},
	{"PROPERTY_USAGE_UPDATE_ALL_IF_MODIFIED", PropertyUsageFlags_PROPERTY_USAGE_UPDATE_ALL_IF_MODIFIED},
	{"PROPERTY_USAGE_SCRIPT_DEFAULT_VALUE", PropertyUsageFlags_PROPERTY_USAGE_SCRIPT_DEFAULT_VALUE},
	{"PROPERTY_USAGE_CLASS_IS_ENUM", PropertyUsageFlags_PROPERTY_USAGE_CLASS_IS_ENUM},
	{"PROPERTY_USAGE_NIL_IS_VARIANT", PropertyUsageFlags_PROPERTY_USAGE_NIL_IS_VARIANT},
	{"PROPERTY_USAGE_ARRAY", PropertyUsageFlags_PROPERTY_USAGE_ARRAY},
	{"PROPERTY_USAGE_ALWAYS_DUPLICATE", PropertyUsageFlags_PROPERTY_USAGE_ALWAYS_DUPLICATE},
	{"PROPERTY_USAGE_NEVER_DUPLICATE", PropertyUsageFlags_PROPERTY_USAGE_NEVER_DUPLICATE},
	{"PROPERTY_USAGE_HIGH_END_GFX", PropertyUsageFlags_PROPERTY_USAGE_HIGH_END_GFX},
	{"PROPERTY_USAGE_NODE_PATH_FROM_SCENE_ROOT", PropertyUsageFlags_PROPERTY_USAGE_NODE_PATH_FROM_SCENE_ROOT},
	{"PROPERTY_USAGE_RESOURCE_NOT_PERSISTENT", PropertyUsageFlags_PROPERTY_USAGE_RESOURCE_NOT_PERSISTENT},
	{"PROPERTY_USAGE_KEYING_INCREMENTS", PropertyUsageFlags_PROPERTY_USAGE_KEYING_INCREMENTS},
	{"PROPERTY_USAGE_DEFERRED_SET_RESOURCE", PropertyUsageFlags_PROPERTY_USAGE_DEFERRED_SET_RESOURCE},
	{"PROPERTY_USAGE_EDITOR_INSTANTIATE_OBJECT", PropertyUsageFlags_PROPERTY_USAGE_EDITOR_INSTANTIATE_OBJECT},
	{"PROPERTY_USAGE_EDITOR_BASIC_SETTING", PropertyUsageFlags_PROPERTY_USAGE_EDITOR_BASIC_SETTING},
	{"PROPERTY_USAGE_READ_ONLY", PropertyUsageFlags_PROPERTY_USAGE_READ_ONLY},
	{"PROPERTY_USAGE_SECRET", PropertyUsageFlags_PROPERTY_USAGE_SECRET},
	{"PROPERTY_USAGE_DEFAULT", PropertyUsageFlags_PROPERTY_USAGE_DEFAULT},
	{"PROPERTY_USAGE_NO_EDITOR", PropertyUsageFlags_PROPERTY_USAGE_NO_EDITOR},
}

// The usage of a field tagged `usage:"PROPERTY_USAGE_A,PROPERTY_USAGE_B"`, the third argument of
// `@export_custom`: these flags in place of the default.
@(private)
usage_of :: proc(field, tag: string) -> (usage: u32) {
	rest := tag
	next: for name in strings.split_iterator(&rest, ",") {
		for u in usage_names {
			if u.name == strings.trim_space(name) {
				usage |= u32(u.flag)
				continue next
			}
		}
		fmt.panicf("godot_odin: field %s: no property usage %s", field, name)
	}
	return
}
// One `hint:"kind"` or `hint:"kind:text"` of a field: the engine hint, the Variant types it fits,
// and whether its text after the colon is required, allowed or refused.
@(private)
Hint_Kind :: struct {
	name:  string,
	hint:  PropertyHint,
	types: bit_set[gde.VariantType],
	text:  enum u8 {NONE, OPTIONAL, REQUIRED},
}

// The `hint` tag's kinds, each named as the GDScript `@export_*` annotation it matches.
@(private)
hint_kinds := [?]Hint_Kind {
	{"color_no_alpha", .PROPERTY_HINT_COLOR_NO_ALPHA, {.COLOR}, .NONE},
	{"multiline", .PROPERTY_HINT_MULTILINE_TEXT, {.STRING, .DICTIONARY}, .OPTIONAL},
	{"placeholder", .PROPERTY_HINT_PLACEHOLDER_TEXT, {.STRING, .STRING_NAME}, .REQUIRED},
	{"password", .PROPERTY_HINT_PASSWORD, {.STRING}, .NONE},
	{"file", .PROPERTY_HINT_FILE, {.STRING}, .OPTIONAL},
	{"file_path", .PROPERTY_HINT_FILE_PATH, {.STRING}, .OPTIONAL},
	{"dir", .PROPERTY_HINT_DIR, {.STRING}, .NONE},
	{"global_file", .PROPERTY_HINT_GLOBAL_FILE, {.STRING}, .OPTIONAL},
	{"global_dir", .PROPERTY_HINT_GLOBAL_DIR, {.STRING}, .NONE},
	{"input_name", .PROPERTY_HINT_INPUT_NAME, {.STRING, .STRING_NAME}, .OPTIONAL},
	{"enum", .PROPERTY_HINT_ENUM, {.INT, .STRING, .STRING_NAME}, .REQUIRED},
	{"flags", .PROPERTY_HINT_FLAGS, {.INT}, .REQUIRED},
	{"exp_easing", .PROPERTY_HINT_EXP_EASING, {.FLOAT}, .OPTIONAL},
	{"layers_2d_render", .PROPERTY_HINT_LAYERS_2D_RENDER, {.INT}, .NONE},
	{"layers_2d_physics", .PROPERTY_HINT_LAYERS_2D_PHYSICS, {.INT}, .NONE},
	{"layers_2d_navigation", .PROPERTY_HINT_LAYERS_2D_NAVIGATION, {.INT}, .NONE},
	{"layers_3d_render", .PROPERTY_HINT_LAYERS_3D_RENDER, {.INT}, .NONE},
	{"layers_3d_physics", .PROPERTY_HINT_LAYERS_3D_PHYSICS, {.INT}, .NONE},
	{"layers_3d_navigation", .PROPERTY_HINT_LAYERS_3D_NAVIGATION, {.INT}, .NONE},
	{"layers_avoidance", .PROPERTY_HINT_LAYERS_AVOIDANCE, {.INT}, .NONE},
	{"node_path", .PROPERTY_HINT_NODE_PATH_VALID_TYPES, {.NODE_PATH}, .REQUIRED},
	{"tool_button", .PROPERTY_HINT_TOOL_BUTTON, {.CALLABLE}, .REQUIRED},
}

// The engine hint and hint text of a value of Variant type `t` in `field`, tagged `hint:"<tag>"`: the kind
// before the first colon, and the text after it as the engine reads it ("*.png,*.jpg" for a file,
// "Idle,Walk,Run" for an enum, "Text,Icon" for a tool button).
@(private)
field_hint :: proc(field: string, t: gde.VariantType, tag: string) -> (u32, string) {
	name, _, text := strings.partition(tag, ":")
	has_text := len(name) < len(tag)
	for k in hint_kinds {
		if k.name != name { continue }
		fmt.assertf(t in k.types, "godot_odin: field %s: hint %s does not fit a value of type %v", field, name, t)
		fmt.assertf(k.text != .NONE || !has_text, "godot_odin: field %s: hint %s takes no text", field, name)
		fmt.assertf(k.text != .REQUIRED || text != "", "godot_odin: field %s: hint %s needs its text, hint:\"%s:...\"", field, name, name)
		return u32(k.hint), text
	}
	fmt.panicf("godot_odin: field %s: no hint %s", field, name)
}

// The builtin Variant type the engine names `name` ("PackedInt32Array"), or NIL for a class name.
@(private)
builtin_named :: proc(name: string) -> gde.VariantType {
	for t in gde.VariantType.BOOL ..< gde.VariantType.VARIANT_MAX {
		if t == .OBJECT { continue }
		s: String
		gde.variant_get_type_name(t, &s)
		text := utf8(s, context.temp_allocator)
		destroy[.STRING](&s)
		if text == name { return t }
	}
	return .NIL
}

// The inspector's picker for an object of `class`, as the engine's own properties state it: a
// resource picker for a Resource class, a node picker for a Node class, none for any other.
@(private)
class_picker :: proc(class: StringName) -> PropertyHint {
	resource_sn := name_of("Resource")
	defer destroy[.STRING_NAME](&resource_sn)
	node_sn := name_of("Node")
	defer destroy[.STRING_NAME](&node_sn)
	db := class_db_singleton()
	if class_db_is_parent_class(db, class, resource_sn) { return .PROPERTY_HINT_RESOURCE_TYPE }
	if class_db_is_parent_class(db, class, node_sn) { return .PROPERTY_HINT_NODE_TYPE }
	return .PROPERTY_HINT_NONE
}

// Whether a file can hold a value of Variant type `type`, or an object of `class`, in a field of
// `owner`, by GDScript's rule for an export: a resource in any class, a node only in a Node class,
// where a scene keeps it as a path, and no other object.
@(private)
can_save :: proc(owner: StringName, type: gde.VariantType, class: StringName) -> bool {
	if type != .OBJECT { return true }
	picker := class_picker(class)
	if picker == .PROPERTY_HINT_NODE_TYPE { return class_picker(owner) == .PROPERTY_HINT_NODE_TYPE }
	return picker == .PROPERTY_HINT_RESOURCE_TYPE
}

// Refuses `field`, whose tag names `class`, when ClassDB has no such class. The field would get no
// picker, and a saved scene would hold a copy of a node in place of its path. Only the editor binary
// refuses, headless or not, so the author learns of a misspelled or late name before exporting. An
// export template may leave out an editor class, which must not stop a shipped game: there the field
// registers with no picker and no message. An engine type the field itself is typed as is never
// checked, for the same reason.
@(private)
check_class :: proc(field: string, class: StringName, name: string) {
	if class_db_class_exists(class_db_singleton(), class) { return }
	fmt.assertf(
		!editor_build(),
		"godot_odin: field %s: its tag names %s, which is no registered class. Call godot.class for every class before godot.fields for any; a script's class_name does not count",
		field, name,
	)
}

// The element type an `array` tag of `field`, or one side of its `dict` tag, names: a builtin type,
// NIL for `Variant`, or OBJECT and the class. The class name is empty for the first two.
@(private)
element_type :: proc(field, text: string) -> (gde.VariantType, ^StringName) {
	if text == "Variant" { return .NIL, &empty_name }
	t := builtin_named(text)
	if t != .NIL { return t, &empty_name }
	class_sn := new(StringName)
	class_sn^ = name_of(text)
	append(&owned, class_sn)
	check_class(field, class_sn^, text)
	return .OBJECT, class_sn
}

// A container's elements, or one side of a dictionary, in a TYPE_STRING hint, as GDScript states
// them for an exported container: "2:" for int, "0:" for Variant, "24/34:Node2D" for a class with a
// picker, "24:RefCounted" for one without. `name` is the class's; a builtin's is left out.
@(private)
element_hint :: proc(type: gde.VariantType, class: ^StringName, name: string) -> string {
	if type != .OBJECT { return fmt.tprintf("%d:", int(type)) }
	picker := class_picker(class^)
	if picker == .PROPERTY_HINT_NONE { return fmt.tprintf("%d:%s", int(type), name) }
	return fmt.tprintf("%d/%d:%s", int(type), int(picker), name)
}

// The ENUM hint text for enum type `id`: "Name:value" for each value, comma-separated, each
// UPPER_SNAKE name capitalized as the engine's String.capitalize does: "HOLE_UP" reads "Hole Up",
// "SWING_1" and "ITEM2" read "Swing 1" and "Item 2", as a digit after a letter starts a word, and
// "A2B" reads "A 2b". Runs of `_` make one space. A digit may not start a name.
// `flags` gives the FLAGS hint text instead, each value as its bit, `1 << value`.
@(private)
enum_hint :: proc(id: typeid, flags := false) -> string {
	b := strings.builder_make(context.temp_allocator)
	for f, i in reflect.enum_fields_zipped(id) {
		if i > 0 { strings.write_byte(&b, ',') }
		in_word := false
		wrote := false
		prev: u8 = 0
		for c, j in transmute([]u8)f.name {
			upper := c >= 'A' && c <= 'Z'
			digit := c >= '0' && c <= '9'
			assert(upper || c == '_' || (digit && j > 0), "godot_odin: enum names are UPPER_SNAKE, digits after the first character")
			defer prev = c
			if c == '_' {
				in_word = false
				continue
			}
			if digit && prev >= 'A' && prev <= 'Z' { in_word = false }
			if in_word {
				strings.write_byte(&b, c + ('a' - 'A') if upper else c)
				continue
			}
			if wrote { strings.write_byte(&b, ' ') }
			strings.write_byte(&b, c)
			in_word = true
			wrote = true
		}
		fmt.sbprintf(&b, ":%d", i64(1) << uint(f.value) if flags else i64(f.value))
	}
	return strings.to_string(b)
}

// The element type of packed array type `t`; NIL for any other type.
@(private)
packed_element :: proc "contextless" (t: gde.VariantType) -> gde.VariantType {
	#partial switch t {
	case .PACKED_BYTE_ARRAY, .PACKED_INT32_ARRAY, .PACKED_INT64_ARRAY: return .INT
	case .PACKED_FLOAT32_ARRAY, .PACKED_FLOAT64_ARRAY: return .FLOAT
	case .PACKED_STRING_ARRAY: return .STRING
	case .PACKED_VECTOR2_ARRAY: return .VECTOR2
	case .PACKED_VECTOR3_ARRAY: return .VECTOR3
	case .PACKED_COLOR_ARRAY: return .COLOR
	case .PACKED_VECTOR4_ARRAY: return .VECTOR4
	}
	return .NIL
}

@(private)
field_meta :: proc "contextless" (f: ^Field) -> gde.ClassMethodArgumentMetadata {
	#partial switch f.type {
	case .INT:
		if f.unsigned {
			switch f.size {
			case 1: return .INT_IS_UINT8
			case 2: return .INT_IS_UINT16
			case 4: return .INT_IS_UINT32
			}
			return .INT_IS_UINT64
		}
		switch f.size {
		case 1: return .INT_IS_INT8
		case 2: return .INT_IS_INT16
		case 4: return .INT_IS_INT32
		}
		return .INT_IS_INT64
	case .FLOAT:
		return .REAL_IS_FLOAT if f.size == 4 else .REAL_IS_DOUBLE
	}
	return .NONE
}

@(private)
read_int :: #force_inline proc "contextless" (p: rawptr, size: int, unsigned: bool) -> i64 {
	if unsigned {
		switch size {
		case 1: return i64((^u8)(p)^)
		case 2: return i64((^u16)(p)^)
		case 4: return i64((^u32)(p)^)
		}
		return (^i64)(p)^
	}
	switch size {
	case 1: return i64((^i8)(p)^)
	case 2: return i64((^i16)(p)^)
	case 4: return i64((^i32)(p)^)
	}
	return (^i64)(p)^
}

@(private)
write_int :: #force_inline proc "contextless" (p: rawptr, size: int, value: i64) {
	switch size {
	case 1: (^i8)(p)^ = i8(value)
	case 2: (^i16)(p)^ = i16(value)
	case 4: (^i32)(p)^ = i32(value)
	case: (^i64)(p)^ = value
	}
}

@(private)
read_float :: #force_inline proc "contextless" (p: rawptr, size: int) -> f64 {
	return f64((^f32)(p)^) if size == 4 else (^f64)(p)^
}

@(private)
write_float :: #force_inline proc "contextless" (p: rawptr, size: int, value: f64) {
	if size == 4 { (^f32)(p)^ = f32(value) } else { (^f64)(p)^ = value }
}

@(private)
field_at :: #force_inline proc "contextless" (instance: gde.ClassInstancePtr, f: ^Field) -> rawptr {
	return rawptr(uintptr(instance) + HEADER + f.offset)
}

// `obj` as a RefCounted when it is one, else nil.
@(private)
counted_object :: proc(obj: rawptr) -> RefCounted {
	return cast_to(Object(obj), RefCounted)
}

// The object the counted field `f` at `p` holds, as a RefCounted when it is one, else nil. A plain
// object that a property write put there is not read, since it may be freed. One that native code
// put there is.
@(private)
held_object :: proc(f: ^Field, p: rawptr) -> RefCounted {
	obj := (^rawptr)(p)^
	if f.plain != 0 && obj != nil && plain_word(f, p)^ == obj { return nil }
	return counted_object(obj)
}

@(private)
plain_word :: #force_inline proc "contextless" (f: ^Field, p: rawptr) -> ^rawptr {
	return (^rawptr)(uintptr(p) + f.plain)
}

// Stores `obj` in the object field `f` at `p`, holding a reference when it is RefCounted and
// releasing the one the field held.
@(private)
store_object :: proc(f: ^Field, p: rawptr, obj: rawptr) {
	if f.weak {
		(^Weak_Id)(p)^ = weak_id(obj)
		return
	}
	if !f.counted {
		(^rawptr)(p)^ = obj
		return
	}
	// What a field of a RefCounted class holds is alive, so the same address is the same object. In a
	// field of class Object a new object may stand where a freed one stood.
	if f.plain == 0 && obj == (^rawptr)(p)^ { return }
	rc := counted_object(obj)
	if rc != nil { ref_counted_reference(rc) }
	old := held_object(f, p)
	(^rawptr)(p)^ = obj
	if f.plain != 0 { plain_word(f, p)^ = obj if rc == nil else nil }
	if old != nil { release(old) }
}

// `obj` with one more reference when it is RefCounted, for returning an engine object that is kept:
// a method's return hands its caller one reference.
share_object :: proc "contextless" (obj: $T) -> T where intrinsics.type_base_type(T) == rawptr {
	// The cast takes no temp, so this thread's context with no mark.
	context = here()
	if rc := counted_object(rawptr(obj)); rc != nil { ref_counted_reference(rc) }
	return obj
}

// Native code's write to an object field of a record at `slot`: holds a reference to `obj` when it is
// RefCounted and releases the one the field held, as a script's assignment does. Null clears.
hold :: proc "contextless" (slot: ^$T, obj: T) where intrinsics.type_base_type(T) == rawptr {
	// The casts take no temp, so this thread's context with no mark.
	context = here()
	if obj == slot^ { return }
	if rc := counted_object(rawptr(obj)); rc != nil { ref_counted_reference(rc) }
	old := slot^
	slot^ = obj
	if rc := counted_object(rawptr(old)); rc != nil { release(rc) }
}

// Native code's write to a StringName field of a record at `slot`: the field keeps its own reference
// to `name`, released at the record's free or the next write.
hold_name :: proc "contextless" (slot: ^StringName, name: StringName) {
	name := name
	copy := name_copy(&name)
	string_name_destroy(slot)
	slot^ = copy
}

@(private)
field_get_ptr :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstTypePtr, ret: gde.TypePtr) {
	f := (^Field)(userdata)
	p := field_at(instance, f)
	#partial switch f.type {
	case .BOOL:
		(^u8)(ret)^ = (^u8)(p)^
	case .INT:
		(^i64)(ret)^ = read_int(p, f.size, f.unsigned)
	case .FLOAT:
		(^f64)(ret)^ = read_float(p, f.size)
	case .OBJECT:
		// The slot is a Ref or a Variant's object, either unreferenced on destroy.
		if f.weak {
			id := (^Weak_Id)(p)^
			obj := weak_object(id)
			// The top bit of an id marks a RefCounted.
			if obj != nil && id & (1 << 63) != 0 {
				gde.ref_set_object(ret, gde.ObjectPtr(obj))
			} else {
				(^rawptr)(ret)^ = obj
			}
			return
		}
		mark := enter()
		context = call_context(mark)
		obj := (^rawptr)(p)^
		if f.counted && held_object(f, p) != nil {
			gde.ref_set_object(ret, gde.ObjectPtr(obj))
		} else {
			(^rawptr)(ret)^ = obj
		}
	case:
		if counted(f.type) {
			field_container_start(f, p)
			destroy[f.type](ret)
			src := [1]gde.ConstTypePtr{p}
			copy_from[f.type](ret, &src[0])
		} else {
			intrinsics.mem_copy(ret, p, f.size)
		}
	}
}

@(private)
field_get_call :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	when ODIN_DEBUG { intrinsics.atomic_add_explicit(&variant_calls, 1, .Relaxed) }
	if count != 0 {
		err.error = .ERROR_TOO_MANY_ARGUMENTS
		err.expected = 0
		return
	}
	f := (^Field)(userdata)
	p := field_at(instance, f)
	#partial switch f.type {
	case .BOOL:
		variant_into((^Variant)(ret), (^u8)(p)^ != 0)
	case .INT:
		variant_into((^Variant)(ret), read_int(p, f.size, f.unsigned))
	case .FLOAT:
		variant_into((^Variant)(ret), read_float(p, f.size))
	case .OBJECT:
		obj := weak_object((^Weak_Id)(p)^) if f.weak else (^rawptr)(p)^
		if obj == nil { gde.variant_new_nil(ret) } else { from_type[.OBJECT](ret, &obj) }
	case:
		field_container_start(f, p)
		from_type[f.type](ret, p)
	}
	err.error = .OK
}

@(private)
field_set_ptr :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstTypePtr, ret: gde.TypePtr) {
	f := (^Field)(userdata)
	p := field_at(instance, f)
	a := args[0]
	#partial switch f.type {
	case .BOOL:
		(^u8)(p)^ = 1 if (^u8)(a)^ != 0 else 0
	case .INT:
		write_int(p, f.size, (^i64)(a)^)
	case .FLOAT:
		write_float(p, f.size, (^f64)(a)^)
	case .OBJECT:
		mark := enter()
		context = call_context(mark)
		store_object(f, p, (^rawptr)(a)^)
	case .ARRAY, .DICTIONARY:
		field_set_container(f, p, a)
	case:
		if counted(f.type) {
			// Copy first: `a` may be this field. The old value goes last: what a Callable bound can
			// run code that reads the field as it is freed.
			tmp, old: [MOST_FIELD]u8
			src := [1]gde.ConstTypePtr{a}
			copy_from[f.type](&tmp, &src[0])
			intrinsics.mem_copy(&old, p, f.size)
			intrinsics.mem_copy(p, &tmp, f.size)
			destroy[f.type](&old)
		} else {
			intrinsics.mem_copy(p, a, f.size)
		}
	}
}

// Sets the Array or Dictionary field at `p` to the one at `src`, as a script's variable is set: the
// field then holds that container itself, and the one it held is left as it was. A typed field takes
// one of another type as a parameter does, converted to a new one, or stays as it is with an error
// logged. The old container goes last: freeing its elements can run code that reads the field.
@(private = "file")
field_set_container :: proc "contextless" (f: ^Field, p: rawptr, src: rawptr) {
	#assert(size_of(Array) == size_of(rawptr) && size_of(Dictionary) == size_of(rawptr))
	took := Arg_Take.SAME
	made: Variant = ---
	if f.array_of != nil {
		if f.type == .ARRAY {
			took = array_take((^Array)(src), f.element, f.array_of, &made)
		} else {
			took = dict_take((^Dictionary)(src), f.key, f.key_of, f.element, f.array_of, &made)
		}
	}
	next: rawptr
	switch took {
	case .REFUSED:
		gde.variant_destroy(&made)
		return
	case .MADE:
		// The field takes the reference `made` holds.
		next = (^rawptr)(&made._opaque[VARIANT_DATA_WORD])^
	case .SAME:
		from := [1]gde.ConstTypePtr{src}
		copy_from[f.type](&next, &from[0])
	}
	old := (^rawptr)(p)^
	(^rawptr)(p)^ = next
	destroy[f.type](&old)
}

// Bytes of the largest counted builtin a field can be: a packed array.
@(private)
MOST_FIELD :: 16

// Bytes of the largest builtin a field can be: a Projection.
@(private)
MOST_VALUE :: 64

@(private)
field_set_call :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	when ODIN_DEBUG { intrinsics.atomic_add_explicit(&variant_calls, 1, .Relaxed) }
	f := (^Field)(userdata)
	// A bool, int or float of the field's own type needs no conversion, context or temp memory.
	if count == 1 && variant_tag(args[0]) == f.type && field_set_scalar(f, field_at(instance, f), args[0]) {
		err.error = .OK
		return
	}
	field_set_slow(f, instance, args, count, err)
}

// Writes `v`, a Variant of `f`'s own type, to the field at `p` when that type is a bool, int or
// float. Reports whether it did.
@(private = "file")
field_set_scalar :: #force_inline proc "contextless" (f: ^Field, p: rawptr, v: gde.ConstVariantPtr) -> bool {
	#partial switch f.type {
	case .BOOL:
		(^u8)(p)^ = 1 if variant_value(u8, v) != 0 else 0
	case .INT:
		write_int(p, f.size, variant_value(i64, v))
	case .FLOAT:
		write_float(p, f.size, variant_value(f64, v))
	case:
		return false
	}
	return true
}

// Every other set: converts the argument, checks object classes and copies builtins.
@(private = "file")
field_set_slow :: proc "contextless" (f: ^Field, instance: gde.ClassInstancePtr, args: [^]gde.ConstVariantPtr, count: gde.Int, err: ^gde.CallError) {
	mark := enter()
	context = call_context(mark)
	if count != 1 {
		err.error = .ERROR_TOO_MANY_ARGUMENTS if count > 1 else .ERROR_TOO_FEW_ARGUMENTS
		err.expected = 1
		return
	}
	v := args[0]
	have := variant_tag(v)
	made: Variant
	reshaped := reshapes(have, f.type) && reshape(v, f.type, &made)
	defer if reshaped { gde.variant_destroy(&made) }
	if reshaped {
		v = &made
		have = f.type
	}
	fits := converts(have, f.type) || (f.type == .OBJECT && have == .OBJECT)
	obj: rawptr
	if fits && have == .OBJECT {
		seen: rawptr
		fits = object_fits((^Variant)(v), f.tag, &seen)
		if fits { to_type[.OBJECT](&obj, auto_cast v) }
		fits = fits && (obj == nil || f.exact == nil || object_is_class(Object(obj), f.exact^))
	}
	if !fits {
		err.error = .ERROR_INVALID_ARGUMENT
		err.argument = 0
		err.expected = i32(f.type)
		return
	}
	p := field_at(instance, f)
	#partial switch f.type {
	case .BOOL:
		(^u8)(p)^ = 1 if variant_bool(v) else 0
	case .INT:
		write_int(p, f.size, variant_int(v))
	case .FLOAT:
		write_float(p, f.size, variant_float(v))
	case .OBJECT:
		store_object(f, p, obj)
	case .ARRAY, .DICTIONARY:
		field_set_container(f, p, internal[f.type](auto_cast v))
	case:
		// Holds any other builtin a field can be, counted or not.
		tmp: [MOST_VALUE]u8
		old: [MOST_VALUE]u8 = ---
		#assert(MOST_VALUE >= size_of(Projection))
		to_type[f.type](&tmp, auto_cast v)
		intrinsics.mem_copy(&old, p, f.size)
		intrinsics.mem_copy(p, &tmp, f.size)
		if counted(f.type) { destroy[f.type](&old) }
	}
	err.error = .OK
}

// A field's value before a write, of any type a field can be, kept for its `on_set` hook.
@(private = "file")
Old_Value :: struct #align (16) {
	bytes:  [MOST_VALUE]u8,
	// The object it holds a reference to, else nil.
	object: RefCounted,
}

// Copies the value of the field `f` at `p` to `old`, which then holds it too. `old_drop` lets go.
@(private = "file")
old_take :: proc(f: ^Field, p: rawptr, old: ^Old_Value) {
	assert(f.size <= MOST_VALUE)
	old.object = nil
	if f.type != .OBJECT && counted(f.type) {
		src := [1]gde.ConstTypePtr{p}
		copy_from[f.type](&old.bytes, &src[0])
		return
	}
	intrinsics.mem_copy(&old.bytes, p, f.size)
	if f.type != .OBJECT || !f.counted { return }
	old.object = held_object(f, p)
	if old.object != nil { ref_counted_reference(old.object) }
}

@(private = "file")
old_drop :: proc(f: ^Field, old: ^Old_Value) {
	if old.object != nil {
		release(old.object)
	} else if f.type != .OBJECT && counted(f.type) {
		destroy[f.type](&old.bytes)
	}
}

// The setter of a field with an `on_set` hook: `field_set_ptr`, then the hook. The hook may free the
// instance, so nothing after it reads the field.
@(private)
field_set_hooked_ptr :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstTypePtr, ret: gde.TypePtr) {
	mark := enter()
	context = call_context(mark)
	f := (^Field)(userdata)
	old: Old_Value = ---
	old_take(f, field_at(instance, f), &old)
	field_set_ptr(userdata, instance, args, ret)
	f.hook(rawptr(uintptr(instance) + HEADER), &old.bytes)
	old_drop(f, &old)
}

// `field_set_call`, then the hook, unless the value was one the field cannot take.
@(private)
field_set_hooked_call :: proc "c" (userdata: rawptr, instance: gde.ClassInstancePtr, args: [^]gde.ConstVariantPtr, count: gde.Int, ret: gde.VariantPtr, err: ^gde.CallError) {
	mark := enter()
	context = call_context(mark)
	f := (^Field)(userdata)
	old: Old_Value = ---
	old_take(f, field_at(instance, f), &old)
	field_set_call(userdata, instance, args, count, ret, err)
	if err.error == .OK { f.hook(rawptr(uintptr(instance) + HEADER), &old.bytes) }
	old_drop(f, &old)
}

// Makes the Array or Dictionary field `f` at `p`, which holds nothing, empty, typed as its tag says.
@(private)
field_container_new :: proc "contextless" (f: ^Field, p: rawptr) {
	make_empty[f.type](p, nil)
	if f.array_of == nil { return }
	if f.type == .DICTIONARY {
		gde.dictionary_set_typed(p, f.key, f.key_of, &nil_variant, f.element, f.array_of, &nil_variant)
		return
	}
	gde.array_set_typed(p, f.element, f.array_of, &nil_variant)
}

// `field_container_new` for a field the class's own code set to `{}`, before a script reads it.
@(private)
field_container_start :: #force_inline proc "contextless" (f: ^Field, p: rawptr) {
	if (f.type == .ARRAY || f.type == .DICTIONARY) && container_unset(p) { field_container_new(f, p) }
}

// Makes the counted fields of a new instance at `self`, which holds a bitwise copy of the template,
// valid: the template's counted values copied and objects referenced; Array and Dictionary fields
// empty, typed as their tag says; a new field its own object.
@(private)
fields_init :: proc(l: ^Layout, self: rawptr) {
	for f in l.fields {
		p := rawptr(uintptr(self) + f.offset)
		#partial switch f.type {
		case .ARRAY, .DICTIONARY:
			field_container_new(f, p)
		case .OBJECT:
			if !f.counted { continue }
			if f.fresh != nil {
				// A RefCounted object returns holding the one reference the field takes over.
				obj := gde.classdb_construct_object3(f.fresh)
				object_notification(Object(obj), 0, false)
				(^rawptr)(p)^ = rawptr(obj)
				continue
			}
			obj := (^rawptr)(p)^
			rc := counted_object(obj)
			if rc != nil { ref_counted_reference(rc) }
			if f.plain != 0 { plain_word(f, p)^ = obj if rc == nil else nil }
		case:
			if l.template != nil && counted(f.type) {
				src := [1]gde.ConstTypePtr{rawptr(uintptr(l.template) + f.offset)}
				copy_from[f.type](p, &src[0])
			}
		}
	}
}

// Destroys an instance's counted fields and releases the objects it holds.
@(private)
fields_release :: proc(l: ^Layout, self: rawptr) {
	for f in l.fields {
		p := rawptr(uintptr(self) + f.offset)
		if f.type == .OBJECT {
			if !f.counted { continue }
			if rc := held_object(f, p); rc != nil { release(rc) }
		} else if counted(f.type) {
			destroy[f.type](p)
		}
	}
}
