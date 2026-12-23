package endpoint

import "core:testing"

// The checks of the endpoint that no other test would miss: each test here fails when its check is
// taken out.

@(private = "file", thread_local)
draws: int

// A random source that gives only zeros, or a value at last, comes to an end.
@(test)
test_client_id_draw :: proc(t: ^testing.T) {
	draws = 0
	testing.expect_value(t, client_id_draw(proc(dst: []u8) {
		draws += 1
		dst[0] = u8(draws > 1000) // a draw without end ends here
	}), 0)
	testing.expect_value(t, draws, CONN_ID_TRIES)
	draws = 0
	testing.expect_value(t, client_id_draw(proc(dst: []u8) {
		draws += 1
		mem_zero(dst)
		if draws == CONN_ID_TRIES { dst[0] = 7 }
	}), 7)
}
