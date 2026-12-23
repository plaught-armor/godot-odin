package codec

import "core:testing"

// Ticks run to the last u32 and stop there: MAX is captured, sent, acked, predicted and replayed
// like any other tick. A loop over ticks that ends at MAX must not wait for a tick past it, so the
// tests here fail after some seconds, not never.

@(private)
MAX :: max(u32)

// Tests only: a server that captured nothing yet goes on from tick, as if it had run that long.
@(private)
server_start_at :: proc(s: ^Server, tick: u32) {
	assert(s.tick == 0, "server_start_at: the server runs already")
	s.tick = tick
	s.ring[tick % SNAP_RING].tick = tick
}

// Inputs filed while the server's tick plus the ring passes MAX: every one up to MAX is held and
// given, none counts as ahead. At a low tick, tick MAX is as far ahead as any other.
@(test)
limit_input_take :: proc(t: ^testing.T) {
	c, _ := test_codec()
	cl: Input_Client
	sv: Input_Server
	testing.expect(t, input_client_init(&cl, &c, context.allocator, nil, 1))
	testing.expect(t, input_server_init(&sv, &c, context.allocator))
	defer input_client_destroy(&cl)
	defer input_server_destroy(&sv)
	move, got: Test_Move
	aim, got_aim: Test_Aim
	LEAD :: 5
	for tick in u32(MAX - 70) ..= MAX {
		aim.target = u16(tick % 4096)
		testing.expect(t, input_client_capture(&cl, tick, {&move, &aim}))
		_, ok := input_server_take(&sv, input_client_encode(&cl, {0, 0}), tick - LEAD)
		testing.expect(t, ok)
	}
	testing.expect_value(t, sv.stats.ahead, 0)
	testing.expect_value(t, sv.stats.inputs, 71)
	for tick in u32(MAX - 31) ..= MAX {
		testing.expect(t, inputs_for(&sv, tick, {&got, &got_aim}))
		testing.expect_value(t, got_aim.target, u16(tick % 4096))
	}
	// Exactly half a ring ahead is held, one more is not, and MAX at a low tick is not.
	for now, i in ([3]u32{MAX - INPUT_RING / 2, MAX - INPUT_RING / 2 - 1, 7}) {
		input_server_reset(&sv)
		_, ok := input_server_take(&sv, input_client_encode(&cl, {0, 0}), now)
		testing.expect(t, ok)
		testing.expect_value(t, sv.stats.inputs, int(i == 0))
		testing.expect_value(t, sv.stats.ahead, int(i != 0))
	}
}
