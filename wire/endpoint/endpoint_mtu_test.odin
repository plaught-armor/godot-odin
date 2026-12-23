package endpoint

import "core:testing"
import "../crypto"
import "../transport"

// Two sides with different mtus: packets over the receiver's own mtu arrive, so a message of many
// pieces does, and one that only fits the sender's packets.
@(test)
test_mtu_unequal :: proc(t: ^testing.T) {
	Side :: struct { h: Conn_Handle, up: bool, got, down: int }
	on :: proc(user: rawptr, e: ^Endpoint, ev: Event) {
		x := (^Side)(user)
		#partial switch ev.kind {
		case .Connected: x.h, x.up = ev.conn, true
		case .Message:   x.got += len(ev.data)
		case .Timed_Out, .Disconnected: x.down += 1
		}
	}
	for server_large in ([?]bool{true, false}) {
		now: i64 = 1_000_000_000
		kp, _ := crypto.keypair_generate()
		e: [2]Endpoint // the side with the large mtu, then the other
		x: [2]Side
		for &p, i in e {
			cfg := Config{channels = CHANS[:], on_event = on, user = &x[i]}
			cfg.transport = {backend = .Udp, bind = transport.addr4(127, 0, 0, 1, 0), mtu = transport.MTU_MAX if i == 0 else 0, log = test_log}
			if server_large == (i == 0) { cfg.role, cfg.keypair = .Server, kp } else { cfg.role, cfg.server_public = .Client, kp.public }
			if !testing.expect(t, open(&p, cfg, context.allocator)) { return }
		}
		defer { close(&e[0], now); close(&e[1], now); logs_reset() }
		s, c := (&e[0]) if server_large else (&e[1]), (&e[1]) if server_large else (&e[0])
		testing.expect(t, connect(c, transport.local(&s.t), nil, now))
		data := make([]u8, 60_000)
		defer delete(data)
		sent := false
		for ms := 0; ms < 3000 && x[1].got < len(data) + 1190; ms += 1 {
			now += 1_000_000
			poll(s, now)
			poll(c, now)
			if !sent && x[0].up && x[1].up {
				sent = true
				testing.expect_value(t, send(&e[0], x[0].h, 0, data, now), Send_Result.Ok) // reliable
				testing.expect_value(t, send(&e[0], x[0].h, 1, data[:1190], now), Send_Result.Ok) // unreliable
			}
		}
		testing.expect(t, sent)
		testing.expect_value(t, x[1].got, len(data) + 1190)
		testing.expect_value(t, x[1].down, 0)
		testing.expect_value(t, e[1].t.stats.rx_truncated, 0)
	}
}
