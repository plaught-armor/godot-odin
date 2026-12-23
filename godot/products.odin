package godot

// GDScript's `a * b` for the types Odin's `*` does not take. Each proc follows the engine's own
// code in core/math of the same version as the type's other procs, single-precision operations in
// the same order, so results match bit for bit.

import "base:intrinsics"

// GDScript's `a * b`, the member picked by the argument types. A transform, basis, quaternion or
// projection on the left applies itself to what is on its right. On the right it applies its inverse,
// taken as its transpose: for one that scales or skews, multiply by its affine_inverse on the left.
// A packed array gives a new one, which the caller destroys or returns.
mul :: proc {
	transform2d_mul_transform2d, transform2d_mul_vector2, transform2d_mul_rect2, transform2d_mul_packed_vector2_array,
	transform2d_mul_float, vector2_mul_transform2d, rect2_mul_transform2d, packed_vector2_array_mul_transform2d,
	transform3d_mul_transform3d, transform3d_mul_vector3, transform3d_mul_aabb, transform3d_mul_plane,
	transform3d_mul_packed_vector3_array, transform3d_mul_float, vector3_mul_transform3d, aabb_mul_transform3d,
	plane_mul_transform3d, packed_vector3_array_mul_transform3d,
	basis_mul_basis, basis_mul_vector3, basis_mul_float, vector3_mul_basis,
	quaternion_mul_quaternion, quaternion_mul_vector3, quaternion_mul_float, float_mul_quaternion, vector3_mul_quaternion,
	projection_mul_projection, projection_mul_vector4, vector4_mul_projection,
}

// Transform2D ------------------------------------------------------------------------------------

// The transform `b`, then the transform `a`.
transform2d_mul_transform2d :: proc "contextless" (a, b: Transform2D) -> Transform2D { return t2_mul(a, b) }
transform2d_mul_vector2 :: proc "contextless" (a: Transform2D, b: Vector2) -> Vector2 { return t2_xform(a, b) }
// The smallest Rect2 around the transformed one.
transform2d_mul_rect2 :: proc "contextless" (a: Transform2D, b: Rect2) -> Rect2 {
	x, y, pos := a.x * b.size.x, a.y * b.size.y, t2_xform(a, b.position)
	return r2_including(r2_including(r2_including({pos, {}}, pos + x), pos + y), pos + x + y)
}
transform2d_mul_packed_vector2_array :: proc "contextless" (a: Transform2D, b: PackedVector2Array) -> (out: PackedVector2Array) {
	b := b
	xs := packed_read_vector2(&b)
	ys := packed_vector2_sized(&out, len(xs))
	#no_bounds_check for x, i in xs { ys[i] = t2_xform(a, x) }
	return
}
transform2d_mul_float :: proc "contextless" (a: Transform2D, b: f64) -> Transform2D {
	k := f32(b)
	return {a.x * k, a.y * k, a.origin * k}
}
vector2_mul_transform2d :: proc "contextless" (a: Vector2, b: Transform2D) -> Vector2 { return t2_xform_inv(b, a) }
rect2_mul_transform2d :: proc "contextless" (a: Rect2, b: Transform2D) -> Rect2 {
	lo, hi := a.position, a.position + a.size
	r := Rect2{t2_xform_inv(b, lo), {}}
	r = r2_including(r, t2_xform_inv(b, {lo.x, hi.y}))
	r = r2_including(r, t2_xform_inv(b, hi))
	return r2_including(r, t2_xform_inv(b, {hi.x, lo.y}))
}
packed_vector2_array_mul_transform2d :: proc "contextless" (a: PackedVector2Array, b: Transform2D) -> (out: PackedVector2Array) {
	a := a
	xs := packed_read_vector2(&a)
	ys := packed_vector2_sized(&out, len(xs))
	#no_bounds_check for x, i in xs { ys[i] = t2_xform_inv(b, x) }
	return
}

// Transform2D::xform_inv.
@(private) t2_xform_inv :: #force_inline proc "contextless" (t: Transform2D, p: Vector2) -> Vector2 {
	v := p - t.origin
	return {v_dot(t.x, v), v_dot(t.y, v)}
}

// Rect2::expand_to, on a size that cannot be negative.
@(private) r2_including :: #force_inline proc "contextless" (r: Rect2, p: Vector2) -> Rect2 {
	lo := v_map2(p, r.position, m_min)
	return {lo, v_map2(p, r.position + r.size, m_max) - lo}
}

// Transform3D ------------------------------------------------------------------------------------

// The transform `b`, then the transform `a`.
transform3d_mul_transform3d :: proc "contextless" (a, b: Transform3D) -> Transform3D {
	return {b_mul(a.basis, b.basis), t3_xform(a, b.origin)}
}
transform3d_mul_vector3 :: proc "contextless" (a: Transform3D, b: Vector3) -> Vector3 { return t3_xform(a, b) }
// The smallest AABB around the transformed one.
transform3d_mul_aabb :: proc "contextless" (a: Transform3D, b: AABB) -> AABB {
	m := transmute(Basis_Rows)a.basis
	lo, hi := b.position, b.position + b.size
	tlo, thi := a.origin, a.origin
	#unroll for i in 0 ..< 3 {
		#unroll for j in 0 ..< 3 {
			e, f := m[i][j] * lo[j], m[i][j] * hi[j]
			tlo[i] += e if e < f else f
			thi[i] += f if e < f else e
		}
	}
	return {tlo, thi - tlo}
}
transform3d_mul_plane :: proc "contextless" (a: Transform3D, b: Plane) -> Plane {
	inv := b_inverse(a.basis)
	return t3_plane(t3_xform(a, b.normal * b.d), basis_transposed(&inv), b.normal)
}
transform3d_mul_packed_vector3_array :: proc "contextless" (a: Transform3D, b: PackedVector3Array) -> (out: PackedVector3Array) {
	b := b
	xs := packed_read_vector3(&b)
	ys := packed_vector3_sized(&out, len(xs))
	#no_bounds_check for x, i in xs { ys[i] = t3_xform(a, x) }
	return
}
transform3d_mul_float :: proc "contextless" (a: Transform3D, b: f64) -> Transform3D {
	return {basis_mul_float(a.basis, b), a.origin * f32(b)}
}
vector3_mul_transform3d :: proc "contextless" (a: Vector3, b: Transform3D) -> Vector3 { return t3_xform_inv(b, a) }
aabb_mul_transform3d :: proc "contextless" (a: AABB, b: Transform3D) -> AABB {
	lo, hi := a.position, a.position + a.size
	r := AABB{t3_xform_inv(b, hi), {}}
	// The other corners as the engine orders them: z changes first, x last.
	#unroll for i in 1 ..< 8 {
		p := t3_xform_inv(b, {lo.x if i & 4 != 0 else hi.x, lo.y if i & 2 != 0 else hi.y, lo.z if i & 1 != 0 else hi.z})
		// AABB::expand_to, on a size that cannot be negative.
		q := v_map2(p, r.position, m_min)
		r = {q, v_map2(p, r.position + r.size, m_max) - q}
	}
	return r
}
plane_mul_transform3d :: proc "contextless" (a: Plane, b: Transform3D) -> Plane {
	b := b
	return t3_plane(t3_xform(transform3d_affine_inverse(&b), a.normal * a.d), basis_transposed(&b.basis), a.normal)
}
packed_vector3_array_mul_transform3d :: proc "contextless" (a: PackedVector3Array, b: Transform3D) -> (out: PackedVector3Array) {
	a := a
	xs := packed_read_vector3(&a)
	ys := packed_vector3_sized(&out, len(xs))
	#no_bounds_check for x, i in xs { ys[i] = t3_xform_inv(b, x) }
	return
}

// Transform3D::xform and xform_inv.
@(private) t3_xform :: #force_inline proc "contextless" (t: Transform3D, v: Vector3) -> Vector3 {
	return t3_basis_xform(t.basis, v) + t.origin
}
@(private) t3_xform_inv :: #force_inline proc "contextless" (t: Transform3D, v: Vector3) -> Vector3 {
	return b_xform_inv(t.basis, v - t.origin)
}

// The plane through `point` whose normal is `normal` turned by `m`.
@(private) t3_plane :: #force_inline proc "contextless" (point: Vector3, m: Basis, normal: Vector3) -> Plane {
	n := v_normalized(t3_basis_xform(m, normal), V3_NOT_FINITE)
	return {n, v_dot(n, point)}
}

// Basis ------------------------------------------------------------------------------------------

// The basis `b`, then the basis `a`.
basis_mul_basis :: proc "contextless" (a, b: Basis) -> Basis { return b_mul(a, b) }
basis_mul_vector3 :: proc "contextless" (a: Basis, b: Vector3) -> Vector3 { return t3_basis_xform(a, b) }
basis_mul_float :: proc "contextless" (a: Basis, b: f64) -> Basis {
	k := f32(b)
	return {a.x * k, a.y * k, a.z * k}
}
vector3_mul_basis :: proc "contextless" (a: Vector3, b: Basis) -> Vector3 { return b_xform_inv(b, a) }

// Basis::xform_inv: each column dotted with the vector.
@(private) b_xform_inv :: #force_inline proc "contextless" (b: Basis, v: Vector3) -> Vector3 {
	return b.x * v.x + b.y * v.y + b.z * v.z
}

// Quaternion -------------------------------------------------------------------------------------

// A Quaternion must not be an array, whose `*` would compile and multiply component by component.
#assert(intrinsics.type_is_struct(Quaternion))

// The rotation `b`, then the rotation `a`.
quaternion_mul_quaternion :: proc "contextless" (a, b: Quaternion) -> Quaternion { return q_mul(a, b) }
// `b` turned by the unit quaternion `a`. One off unit length is an error and gives `b`.
quaternion_mul_vector3 :: proc "contextless" (a: Quaternion, b: Vector3) -> Vector3 {
	if math_checks && !q_is_normalized(a) {
		math_error(Q_NOT_NORMALIZED)
		return b
	}
	u := Vector3{a.x, a.y, a.z}
	uv := v3_cross(u, b)
	return b + ((uv * a.w) + v3_cross(u, uv)) * 2
}
quaternion_mul_float :: proc "contextless" (a: Quaternion, b: f64) -> Quaternion { return transmute(Quaternion)(q4(a) * f32(b)) }
float_mul_quaternion :: proc "contextless" (a: f64, b: Quaternion) -> Quaternion { return quaternion_mul_float(b, a) }
vector3_mul_quaternion :: proc "contextless" (a: Vector3, b: Quaternion) -> Vector3 { return quaternion_mul_vector3(q_inverse(b), a) }

// Projection -------------------------------------------------------------------------------------

projection_mul_projection :: proc "contextless" (a, b: Projection) -> Projection { return proj_of(proj_mul(proj_cols(a), proj_cols(b))) }
projection_mul_vector4 :: proc "contextless" (a: Projection, b: Vector4) -> Vector4 {
	return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
}
vector4_mul_projection :: proc "contextless" (a: Vector4, b: Projection) -> Vector4 {
	return {v_dot(b.x, a), v_dot(b.y, a), v_dot(b.z, a), v_dot(b.w, a)}
}

// Packed arrays ----------------------------------------------------------------------------------

// Makes `out`, which must be all zero bits, an array of `n` elements to be written.
@(private) packed_vector2_sized :: #force_inline proc "contextless" (out: ^PackedVector2Array, n: int) -> []Vector2 {
	if n == 0 { return nil }
	if packed_layout_known { return packed_storage(Vector2, out, n)[:n] }
	out^ = packed_vector2_array_new()
	packed_vector2_array_resize(out, i64(n))
	return packed_write_vector2(out)
}
@(private) packed_vector3_sized :: #force_inline proc "contextless" (out: ^PackedVector3Array, n: int) -> []Vector3 {
	if n == 0 { return nil }
	if packed_layout_known { return packed_storage(Vector3, out, n)[:n] }
	out^ = packed_vector3_array_new()
	packed_vector3_array_resize(out, i64(n))
	return packed_write_vector3(out)
}
