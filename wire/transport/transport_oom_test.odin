package transport

import "core:mem"
import "core:testing"

// Fails allocation number `at` (from 1), and counts what is live.
@(private = "file")
Oom :: struct { track: mem.Tracking_Allocator, n, at: int }

@(private = "file")
oom_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	o := (^Oom)(data)
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
		if size > 0 {
			o.n += 1
			if o.n == o.at { return nil, .Out_Of_Memory }
		}
	}
	return mem.tracking_allocator_proc(&o.track, mode, size, alignment, old, old_size, loc)
}

@(private = "file", thread_local)
errors: int

// Every allocation of open fails in turn, on each backend: open says so and close frees the rest.
// Uring alone can go on, on the Udp backend.
@(test)
test_open_out_of_memory :: proc(t: ^testing.T) {
	parent: Transport // for .Shared
	testing.expect(t, open(&parent, {backend = .Udp, bind = addr4(127, 0, 0, 1, 0)}, context.allocator))
	defer close(&parent)
	for b in Backend {
		for all in ([2]bool{false, true}) { // the conditioner, GSO and GRO
			at := 1
			for ; at < 100; at += 1 {
				link: Ring_Link
				if !testing.expect(t, ring_link_init(&link, 64, MTU_DEFAULT, context.allocator)) { return }
				defer ring_link_destroy(&link, context.allocator)
				o := Oom{at = at}
				mem.tracking_allocator_init(&o.track, context.allocator)
				o.track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
				defer mem.tracking_allocator_destroy(&o.track)
				errors = 0
				cfg := Config{backend = b, bind = addr4(127, 0, 0, 1, 0), link = &link, gso = all, gro = all, cond = {enabled = all && b != .Shared}, parent = &parent}
				cfg.log = proc(level: Log_Level, msg: string) { errors += int(level == .Error) }
				tr: Transport
				ok := open(&tr, cfg, {oom_proc, &o})
				hit := o.n >= at
				if hit {
					testing.expectf(t, errors > 0, "%v, all %v: allocation %d failed without an error", b, all, at)
					testing.expectf(t, !ok || b == .Uring, "%v, all %v: open worked without allocation %d", b, all, at)
				}
				close(&tr)
				testing.expect_value(t, len(o.track.allocation_map), 0)
				testing.expect_value(t, len(o.track.bad_free_array), 0)
				if !hit { testing.expect(t, ok); break }
			}
			testing.expect(t, at >= 3 && at < 100)
		}
	}
}
