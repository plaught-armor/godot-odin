package endpoint

import "core:mem"
import "core:testing"
import "../crypto"
import "../transport"

@(private = "file")
Closer :: struct {
	now:    i64,
	at:     Event_Kind,
	h:      Conn_Handle,
	up:     bool, // the server saw the client connect
	closed: bool, // the client called close
	after:  int, // events the client got after it
	bye:    bool, // the server saw the client leave
}

@(private = "file")
closer_event :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
	x := (^Closer)(user)
	if e.cfg.role == .Server {
		#partial switch ev.kind {
		case .Connected:    x.h, x.up = ev.conn, true
		case .Disconnected: x.bye = true
		}
		return
	}
	if x.closed { x.after += 1; return }
	if ev.kind == x.at {
		close(e, x.now)
		close(e, x.now)
		x.closed = true
	}
}

// close in the callback of every event a client can get: it takes effect when the poll ends, no
// event follows it, the server hears of it, and all memory is freed once.
@(test)
test_close_in_callback :: proc(t: ^testing.T) {
	kp, _ := crypto.keypair_generate()
	for security in Security {
		for at in Event_Kind {
			track: mem.Tracking_Allocator
			mem.tracking_allocator_init(&track, context.allocator)
			track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
			defer mem.tracking_allocator_destroy(&track)
			defer logs_reset()
			x := Closer{now = 1_000_000_000, at = at}
			s, c: Endpoint
			cfg := Config{channels = CHANS[:], on_event = closer_event, user = &x, security = security}
			cfg.transport = {backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0), log = test_log}
			sc, cc := cfg, cfg
			sc.role, sc.keypair = .Server, kp
			cc.role, cc.server_public = .Client, kp.public
			if at == .Refused { cc.build_hash = 1 }
			if !testing.expect(t, open(&s, sc, context.allocator)) { return }
			defer close(&s, x.now)
			if !testing.expect(t, open(&c, cc, mem.tracking_allocator(&track))) { return }
			testing.expect(t, connect(&c, transport.local(&s.t), nil, x.now))
			acted := false
			for ms := 0; ms < 20_000 && !x.closed; ms += 1 {
				x.now += 1_000_000
				if at != .Connect_Failed && !(at == .Timed_Out && acted) { poll(&s, x.now) }
				if x.up && ms >= 50 && !acted {
					acted = true
					#partial switch at {
					case .Message: // three wait for the poll that closes
						for _ in 0 ..< 3 { testing.expect_value(t, send(&s, x.h, 0, []u8{1, 2, 3}, x.now), Send_Result.Ok) }
						flush(&s, x.now)
					case .Disconnected:
						disconnect(&s, x.h, x.now)
						flush(&s, x.now)
					}
				}
				poll(&c, x.now)
			}
			testing.expectf(t, x.closed, "%v, %v: the event never came", security, at)
			testing.expectf(t, x.after == 0, "%v, %v: %d events after close", security, at, x.after)
			testing.expectf(t, c.conns == nil && !c.polling && !c.closing, "%v, %v: not closed when poll returned", security, at)
			if at == .Connected || at == .Message {
				for _ in 0 ..< 5 { x.now += 1_000_000; poll(&s, x.now) }
				testing.expectf(t, x.bye, "%v, %v: the server never heard of it", security, at)
			}
			testing.expectf(t, len(track.allocation_map) == 0, "%v, %v: %d allocations leaked", security, at, len(track.allocation_map))
			testing.expectf(t, len(track.bad_free_array) == 0, "%v, %v: %d bad frees", security, at, len(track.bad_free_array))
		}
	}
}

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
