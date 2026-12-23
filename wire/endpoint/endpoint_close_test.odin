package endpoint

import "core:mem"
import "core:testing"
import "../crypto"
import "../transport"

// A second close does nothing, on each backend's own way out.
@(test)
test_close_twice :: proc(t: ^testing.T) {
	kp, _ := crypto.keypair_generate()
	for security in Security {
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
		defer mem.tracking_allocator_destroy(&track)
		defer logs_reset()
		e: Endpoint
		cfg := Config{role = .Server, keypair = kp, channels = CHANS[:], security = security}
		cfg.transport = {backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0), log = test_log}
		if !testing.expect(t, open(&e, cfg, mem.tracking_allocator(&track))) { return }
		close(&e, 1)
		close(&e, 2)
		testing.expectf(t, len(track.allocation_map) == 0, "%v: %d allocations leaked", security, len(track.allocation_map))
		testing.expectf(t, len(track.bad_free_array) == 0, "%v: %d bad frees", security, len(track.bad_free_array))
	}
}
