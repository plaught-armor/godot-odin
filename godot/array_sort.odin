// The sort `array_stored_sort` gives a mix of elements: the engine's own steps, SortArray of
// core/templates/sort_array.h with _ArrayVariantSort, so elements that neither sorts before end
// where the engine leaves them. A mix may have no order: null is not below a float nor above it. The
// engine's walks then run past the array, and only its debug build stops them. These stop in
// every build, with the error the debug build prints.
package godot

import gde "../gdextension"

// Up to this many elements a part is left to the insertion sort at the end.
@(private="file")
INTROSORT_THRESHOLD :: 16

// Sorts `xs`, which no other Array shares, in place. The elements move as they are, with no
// reference taken or given back.
@(private)
variants_sort :: proc "contextless" (xs: []Variant) {
	if len(xs) < 2 { return }
	depth := 0
	// Halves the length each step, so 64 steps cover any.
	for n := len(xs); n > 1; n >>= 1 { depth += 2 }
	variants_introsort(xs, 0, len(xs), depth)
	head := min(len(xs), INTROSORT_THRESHOLD)
	for i in 1 ..< head { variants_insert(xs, i, true) }
	for i in head ..< len(xs) { variants_insert(xs, i, false) }
}

// Whether `x` sorts before `y`, false for a pair `<` does not take.
@(private="file")
variant_before :: #force_inline proc "contextless" (x, y: ^Variant) -> bool {
	if less, ok := array_less(x, y); ok { return less }
	return variant_before_rest(x, y)
}

// Two bools, two vectors of one type by the first component that differs, and two texts here, and
// the engine for the rest. Out of line, so the pairs `array_less` takes save no registers for it.
@(private="file")
variant_before_rest :: #force_no_inline proc "contextless" (x, y: ^Variant) -> bool {
	tx, ty := variant_tag(x), variant_tag(y)
	p, q := rawptr(&x._opaque[VARIANT_DATA_WORD]), rawptr(&y._opaque[VARIANT_DATA_WORD])
	if tx == ty {
		#partial switch tx {
		case .BOOL:     return !(^bool)(p)^ && (^bool)(q)^
		case .VECTOR2:  return lanes_before((^[2]f32)(p), (^[2]f32)(q))
		case .VECTOR3:  return lanes_before((^[3]f32)(p), (^[3]f32)(q))
		case .VECTOR4:  return lanes_before((^[4]f32)(p), (^[4]f32)(q))
		case .VECTOR2I: return lanes_before((^[2]i32)(p), (^[2]i32)(q))
		case .VECTOR3I: return lanes_before((^[3]i32)(p), (^[3]i32)(q))
		case .VECTOR4I: return lanes_before((^[4]i32)(p), (^[4]i32)(q))
		}
	}
	if text_tag(tx) && text_tag(ty) {
		if out, valid, done := string_evaluate(.LESS, x, y); done { return valid && variant_value(bool, &out) }
	}
	out: Variant
	valid: gde.Bool
	gde.variant_evaluate(.LESS, x, y, &out, &valid)
	// A comparison answers a bool or null, neither of which owns storage.
	return valid != 0 && variant_value(bool, &out)
}

@(private="file")
lanes_before :: #force_inline proc "contextless" (x, y: ^[$N]$E) -> bool {
	for i in 0 ..< N - 1 {
		if x[i] != y[i] { return x[i] < y[i] }
	}
	return x[N - 1] < y[N - 1]
}

@(private="file")
bad_order :: #force_no_inline proc "contextless" () {
	raw_error_ptr("bad comparison function; sorting will be broken", "Array.sort", #file, #line, 0)
}

// Quicksort of `xs[first:last]` down to parts of INTROSORT_THRESHOLD, or heapsort of what is left
// after `depth` cuts. Each call and each turn takes one from `depth`, which bounds both.
@(private="file")
variants_introsort :: proc "contextless" (xs: []Variant, first, last, depth: int) {
	last := last
	for left := depth; last - first > INTROSORT_THRESHOLD; {
		if left == 0 {
			variants_heapsort(xs[first:last])
			return
		}
		left -= 1
		cut := variants_partition(xs, first, last, variants_median(xs, first, first + (last - first) / 2, last - 1))
		variants_introsort(xs, cut, last, left)
		last = cut
	}
}

@(private="file")
variants_median :: proc "contextless" (xs: []Variant, ai, bi, ci: int) -> int {
	a, b, c := &xs[ai], &xs[bi], &xs[ci]
	if variant_before(a, b) {
		if variant_before(b, c) { return bi }
		return ci if variant_before(a, c) else ai
	}
	if variant_before(a, c) { return ai }
	return ci if variant_before(b, c) else bi
}

// Splits `xs[first:last]` around the element at `pivot` and returns where. The walks stop at the
// index `pivot` even after a swap moved the element away, as the engine's do.
@(private="file")
variants_partition :: proc "contextless" (xs: []Variant, first, last, pivot: int) -> int {
	i, j, at := first, last, pivot
	// Each turn moves `i` up and `j` down, so half the length bounds them.
	for _ in 0 ..= (last - first) / 2 {
		for i != pivot && variant_before(&xs[i], &xs[at]) {
			if i == last - 1 { bad_order(); break }
			i += 1
		}
		j -= 1
		for j != pivot && variant_before(&xs[at], &xs[j]) {
			if j == first { bad_order(); break }
			j -= 1
		}
		if i >= j { return i }
		if at == i { at = j } else if at == j { at = i }
		xs[i], xs[j] = xs[j], xs[i]
		i += 1
	}
	return i
}

// Moves `xs[i]` down to its place among the sorted elements before it. With `guarded` the first
// element is compared first, as the engine does for the first INTROSORT_THRESHOLD elements.
@(private="file")
variants_insert :: proc "contextless" (xs: []Variant, i: int, guarded: bool) {
	v := xs[i]
	hole := i
	if guarded && variant_before(&v, &xs[0]) {
		for ; hole > 0; hole -= 1 { xs[hole] = xs[hole - 1] }
	} else {
		for variant_before(&v, &xs[hole - 1]) {
			if hole == 1 { bad_order(); break }
			xs[hole] = xs[hole - 1]
			hole -= 1
		}
	}
	xs[hole] = v
}

@(private="file")
variants_heapsort :: proc "contextless" (xs: []Variant) {
	n := len(xs)
	for k in 1 ..= n / 2 {
		parent := n / 2 - k
		variants_sift(xs, parent, xs[parent])
	}
	for k in 1 ..< n {
		last := n - k
		v := xs[last]
		xs[last] = xs[0]
		variants_sift(xs[:last], 0, v)
	}
}

// Puts `v` in the heap `xs` below the hole at `top`: the hole goes down to a leaf by the larger
// child, then `v` rises from there.
@(private="file")
variants_sift :: proc "contextless" (xs: []Variant, top: int, v: Variant) {
	v := v
	hole := top
	child := 2 * hole + 2
	for child < len(xs) {
		if variant_before(&xs[child], &xs[child - 1]) { child -= 1 }
		xs[hole] = xs[child]
		hole = child
		child = 2 * (child + 1)
	}
	if child == len(xs) {
		xs[hole] = xs[child - 1]
		hole = child - 1
	}
	for hole > top {
		parent := (hole - 1) / 2
		if !variant_before(&xs[parent], &v) { break }
		xs[hole] = xs[parent]
		hole = parent
	}
	xs[hole] = v
}
