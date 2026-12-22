package codec

import "core:math"
import "core:math/rand"
import "core:slice"
import "core:testing"

import "wire:bits"

// norm<=L: what an honest encoder sends is always taken, and nothing longer than L is.

// An honest vector of n components at length len, some components zero.
@(private = "file")
norm_vec :: proc(g: rand.Generator, $N: int, length: f64) -> (x: [N]f32) {
	v: [N]f64
	sum: f64
	for sum == 0 {
		for &c in v {
			c = rand.float64(g) * 2 - 1
			if rand.uint32(g) % 4 == 0 { c = 0 }
			sum += c * c
		}
	}
	for c in 0 ..< N { x[c] = f32(v[c] * length / math.sqrt(sum)) }
	return
}

// One field: vectors of every length around the limit, through the capture and its check, and the
// message put and its get.
@(private = "file")
norm_honest :: proc(t: ^testing.T, $N: int, $MIN, $Q: f64, $STEPS: u64, $LIMIT: f64, loc := #caller_location) {
	lg: Msg_Log
	for &l in lg.logged { l = max(u64) }
	for seed in u64(1) ..= 8 {
		r := rand.create(seed)
		g := rand.default_random_generator(&r)
		scales := [?]f64{1, 1 - 1e-7, 1 + 1e-7, 1 - Q / LIMIT, 1 + Q / LIMIT, 0, 3}
		for i in 0 ..< 2000 {
			scale := scales[i % len(scales)]
			if scale == 0 { scale = 0.5 + rand.float64(g) }
			x := norm_vec(g, N, LIMIT * scale)
			blk: [N]u32
			cs := Capture_Stats{logged_clamp = max(u64)}
			cap_f32_id(raw_data(&x), blk[:], nil, 0, 1, &cs, nil, "F", N, 1, MIN, Q, 1 / Q, STEPS, false, LIMIT, false)
			if !testing.expectf(t, check_norm(blk[:], {0}, {}, 1, N, MIN, Q, LIMIT), "seed %d: %v, captured as %v, is refused", seed, x, blk, loc = loc) { return }
			buf: [N * 4 + 8]u8
			w := bits.writer(buf[:])
			o := Msg_Out{lg = &lg}
			if !testing.expect(t, mput_f32(&w, &o, raw_data(&x), N, MIN, Q, 1 / Q, STEPS, 32, 0, false, LIMIT, 0), loc = loc) { return }
			bits.finish(&w)
			rd := bits.reader(buf[:])
			y: [N]f32
			if !testing.expectf(t, mget_f32(&rd, raw_data(&y), N, MIN, Q, STEPS, 32, 0, LIMIT), "seed %d: %v, put in a message, is refused", seed, x, loc = loc) { return }
		}
	}
}

// What an honest client captures or puts is taken, whatever its length: every norm<= field of the
// repo's codecs, limits that are not round, and grids where -MIN * (1 / Q) falls just under the
// whole number of steps to zero (0.0861 / 0.0123 gives 6.999999999999999).
@(test)
norm_honest_taken :: proc(t: ^testing.T) {
	norm_honest(t, 2, -1.0, 0.008, 251, 1.0) // Test_Move, Bench_Move
	norm_honest(t, 3, -100.0, 0.01, 20001, 50.0) // Test_Bulk
	norm_honest(t, 2, -1.0, 0.01, 201, 1.0) // the docs' sample
	norm_honest(t, 2, -1.0, 0.008, 251, 0.7371)
	norm_honest(t, 3, -1.0, 0.008, 251, 0.7371)
	norm_honest(t, 4, -1.0, 0.008, 251, 0.7371)
	norm_honest(t, 4, -20.0, 0.001, 40001, 17.3205)
	norm_honest(t, 2, -0.0861, 0.0123, 15, 0.0861)
	norm_honest(t, 3, -0.0861, 0.0123, 15, 0.0286971)
	norm_honest(t, 4, -0.0003, 0.0001, 7, 0.000099989)
}

// Every vector of the grid is taken when its length is at most the limit and refused when it is
// longer, in the check of a snapshot or input and in a message's get.
@(private = "file")
norm_grid :: proc(t: ^testing.T, $MIN, $Q: f64, $STEPS: u64, $LIMIT: f64, loc := #caller_location) {
	zero := int(math.round(-MIN / Q))
	taken, refused := 0, 0
	for a in 0 ..< int(STEPS) {
		for b in 0 ..< int(STEPS) {
			x, y := f64(a - zero) * Q, f64(b - zero) * Q
			want := math.sqrt(x * x + y * y) <= LIMIT * (1 + 1e-7)
			blk := [2]u32{u32(a), u32(b)}
			buf: [16]u8
			w := bits.writer(buf[:])
			bits.put(&w, blk[0], 32)
			bits.put(&w, blk[1], 32)
			bits.finish(&w)
			rd := bits.reader(buf[:])
			v: [2]f32
			got := check_norm(blk[:], {0}, {}, 1, 2, MIN, Q, LIMIT)
			got_msg := mget_f32(&rd, raw_data(&v), 2, MIN, Q, STEPS, 32, 0, LIMIT)
			if !testing.expectf(t, got == want && got_msg == want, "step %d, %d, length %v of %v: taken %v, in a message %v", a, b, math.sqrt(x * x + y * y), LIMIT, got, got_msg, loc = loc) { return }
			if want { taken += 1 } else { refused += 1 }
		}
	}
	testing.expect(t, taken > 0 && refused > 0, loc = loc)
}

@(test)
norm_past_limit_refused :: proc(t: ^testing.T) {
	norm_grid(t, -1.0, 0.008, 251, 1.0)
	norm_grid(t, -1.0, 0.01, 201, 1.0)
	norm_grid(t, -1.0, 0.008, 251, 0.7371)
	norm_grid(t, -0.0861, 0.0123, 15, 0.0861)
}

// The shortest vector past the limit, in a whole input packet (msg_norm_past_limit has the message).
@(test)
norm_past_limit_input :: proc(t: ^testing.T) {
	c, _ := test_codec()
	input :: proc(t: ^testing.T, c: ^Codec, stick: [2]f32) -> []u8 {
		cl: Input_Client
		testing.expect(t, input_client_init(&cl, c, context.allocator))
		defer input_client_destroy(&cl)
		m, a := Test_Move{stick = stick}, Test_Aim{}
		testing.expect(t, input_client_capture(&cl, 1, {&m, &a}))
		return slice.clone(input_client_encode(&cl, {}), context.temp_allocator)
	}
	take :: proc(t: ^testing.T, c: ^Codec, pkt: []u8) -> bool {
		sv: Input_Server
		testing.expect(t, input_server_init(&sv, c, context.allocator))
		defer input_server_destroy(&sv)
		_, ok := input_server_take(&sv, pkt, 1)
		return ok
	}
	ia, ib, ic := input(t, &c, {1, 0}), input(t, &c, {0.992, 0}), input(t, &c, {0.992, 0.008})
	testing.expect(t, take(t, &c, ia) && take(t, &c, ib) && take(t, &c, ic))
	testing.expect(t, !take(t, &c, norm_splice(t, ia, ib, ic)), "a stick at {1, 0.008} is taken")
	free_all(context.temp_allocator)
}

// A packet with a vector no honest sender makes, from three honest ones that differ in one component
// each: the fields sit at fixed bits, so a ^ b ^ c has the x of a and the y of c.
@(private)
norm_splice :: proc(t: ^testing.T, a, b, c: []u8) -> []u8 {
	out := slice.clone(a, context.temp_allocator)
	if !testing.expect(t, len(a) == len(b) && len(b) == len(c)) { return out }
	for &x, i in out { x ~= b[i] ~ c[i] }
	return out
}
