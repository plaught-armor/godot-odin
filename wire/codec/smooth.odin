package codec

// Smoothing of the predicted ids' corrections: what the generated smooth procs call, a field at a
// time. Each predicted slot of a kind has smooth_w offsets, in field order: n for a float field
// of n components, 4 for a quaternion (x, y, z, w). A float field draws as state + offset; a
// quaternion as offset * state. A correction from old to new folds old - new into a float offset
// (taken the short way round for a wrapped field) and offset * old * conj(new) into a quaternion
// offset, so the drawn value does not move when the state jumps. Then the offsets decay toward
// zero and the identity.

import "core:math"

Smooth_Op :: enum u8 {
	Reset, // the slots' offsets to zero and the identity
	Save,  // the ids' state into save, the old side of a correction
	Fold,  // the correction from save to the ids' state into the offsets; snap > 0 drops an offset past it
	Decay, // the slots' offsets toward zero and the identity: a float offset times decay, a quaternion nlerped by 1 - decay
	Draw,  // the ids' drawn values into dst
}

// src and dst point at the game's storage as the other procs take it (one ^#soa[] of max_n slots);
// ids[i] is predicted in slot slots[i], whose offsets are offs[slots[i] * smooth_w:][:smooth_w], and
// save holds smooth_w values per i. Reset and Decay read slots only.
Smooth_Proc :: #type proc "contextless" (op: Smooth_Op, src, dst: []rawptr, ids, slots: []u32, offs, save: []f32, snap, decay: f32)

smooth_f32 :: #force_inline proc "contextless" (op: Smooth_Op, src, dst: [^]f32, ids, slots: []u32, offs, save: []f32, w, at: int, $N: int, range, snap, decay: f32) {
	for s, i in slots {
		o := offs[int(s) * w + at:][:N]
		switch op {
		case .Reset:
			for &v in o { v = 0 }
		case .Decay:
			for &v in o { v *= decay }
		case .Save:
			sv := save[i * w + at:][:N]
			for c in 0 ..< N { sv[c] = src[int(ids[i]) * N + c] }
		case .Fold:
			sv := save[i * w + at:][:N]
			d2: f32
			for c in 0 ..< N {
				d := sv[c] - src[int(ids[i]) * N + c]
				if range > 0 { d -= range * math.round(d / range) }
				o[c] += d
				d2 += o[c] * o[c]
			}
			if snap > 0 && d2 > snap * snap { for &v in o { v = 0 } }
		case .Draw:
			for c in 0 ..< N { dst[int(ids[i]) * N + c] = src[int(ids[i]) * N + c] + o[c] }
		}
	}
}

smooth_quat :: #force_inline proc "contextless" (op: Smooth_Op, src, dst: [^][4]f32, ids, slots: []u32, offs, save: []f32, w, at: int, decay: f32) {
	for s, i in slots {
		o := (^[4]f32)(&offs[int(s) * w + at])
		switch op {
		case .Reset:
			o^ = {0, 0, 0, 1}
		case .Decay:
			o^ = quat_norm(quat_short(o^) * decay + {0, 0, 0, 1 - decay})
		case .Save:
			(^[4]f32)(&save[i * w + at])^ = src[ids[i]]
		case .Fold:
			old := (^[4]f32)(&save[i * w + at])^
			new := src[ids[i]]
			o^ = quat_norm(quat_mul(quat_mul(o^, old), {-new.x, -new.y, -new.z, new.w}))
		case .Draw:
			dst[ids[i]] = quat_mul(o^, src[ids[i]])
		}
	}
}

// Hamilton product, components x, y, z, w.
@(private)
quat_mul :: #force_inline proc "contextless" (a, b: [4]f32) -> [4]f32 {
	return {
		a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
		a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
		a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
		a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
	}
}

// The same rotation with w >= 0, the short way to the identity.
@(private)
quat_short :: #force_inline proc "contextless" (q: [4]f32) -> [4]f32 {
	return -q if q.w < 0 else q
}

@(private)
quat_norm :: #force_inline proc "contextless" (q: [4]f32) -> [4]f32 {
	n2 := q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w
	return q / math.sqrt(n2) if n2 > 1e-24 else {0, 0, 0, 1}
}
