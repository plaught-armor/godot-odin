// Client prediction through godot/Netsync: a client flies its own ship over the Ring link at 10%
// loss both ways and 50 ms of jitter, the server owning it to the client (set_owned) and knocking
// it aside every PRED_KNOCK ticks, which the client cannot predict. The client runs its frames at
// about 143 Hz, PRED_FRAME_NS apart, against the server's 60 Hz ticks. Each knock is a correction
// that moves the predicted state at once; what client_draw gives must glide instead. Then the
// loss stops and the ship rests, and the prediction must land on the server's state exactly.
// src/gen_pred_codec.odin is the codec (tools/codecgen, build.sh checks it is current).
package example

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "wire:transport"
import "wire:crypto"
import "wire:endpoint"
import "wire:codec"
import "../../godot/Netsync"

// The ship's state, and the client's input for it.
Pred_Ship :: struct {
	pos: [3]f32 `wire:"min=-4096,max=4096,q=0.001"`,
}

Pred_Move :: struct {
	stick: [2]f32 `wire:"min=-1,max=1,q=0.008"`,
}

PRED_SHIPS :: 4
PRED_SPEED :: 6 // units a second at full stick
PRED_FRAME_NS :: 7_000_000
PRED_KNOCK :: 150 // ticks between the server's knocks
PRED_KNOCK_X :: 2
PRED_TICKS :: 900
PRED_SETTLE :: 120 // ticks after the join before steps are measured
PRED_JITTER_NS :: 50_000_000

// Both sides of one predicted ship. Allocate it with new: the endpoints, the codec and the ship
// slices must not move once pred_sim_open ran.
Pred_Sim :: struct {
	codec:     codec.Codec,
	sw, cw:    #soa[]Pred_Ship, // the server's ships, the client's
	drawn:     #soa[]Pred_Ship, // client_draw's output
	smove:     Pred_Move,
	cmove:     Pred_Move,
	server:    Netsync.Server,
	client:    Netsync.Client,
	se, ce:    endpoint.Endpoint,
	link:      transport.Ring_Link,
	opened:    bit_set[Net_Opened],
	now:       i64,
	next_tick:  i64, // the host times of the server's next tick and the client's next frame
	next_frame: i64,
	ship:      u32,
	spawned:   bool,
	steering:  bool, // the client moves its stick; false once the ship is to rest
	knocks:    int,
	bad:       int,
	// Frame to frame, once settled: how far the state and the drawn ship moved past what the
	// frame's ticks can move it (raw jumps count the state's steps more than 0.5 over).
	measured:  bool,
	last_pos:  [3]f32,
	last_draw: [3]f32,
	raw_jumps: int,
	raw_over:  f32,
	draw_over: f32,
}

pred_ship_step :: proc "contextless" (ships: #soa[]Pred_Ship, id: u32, mv: Pred_Move) {
	ships.pos[id] += [3]f32{mv.stick.x, 0, mv.stick.y} * (PRED_SPEED / 60.0)
}

pred_client_step :: proc(user: rawptr, tick: u32, replay: bool) {
	s := (^Pred_Sim)(user)
	if codec.predict_has(&s.client.pred, 0, s.ship) { pred_ship_step(s.cw, s.ship, s.cmove) }
}

pred_server_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	Netsync.server_event(&(^Pred_Sim)(user).server, ev)
}

pred_client_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	Netsync.client_event(&(^Pred_Sim)(user).client, ev)
}

pred_sim_open :: proc(s: ^Pred_Sim, seed: u64) -> bool {
	s.now = 1_000_000_000
	s.next_tick, s.next_frame = s.now, s.now
	s.steering = true
	s.codec = pship_codec(Netsync.engine_log) or_return
	s.sw = make(#soa[]Pred_Ship, PRED_SHIPS)
	s.cw = make(#soa[]Pred_Ship, PRED_SHIPS)
	s.drawn = make(#soa[]Pred_Ship, PRED_SHIPS)
	s.opened += {.Worlds}
	max_n := [1]int{PRED_SHIPS}
	if !Netsync.server_init(&s.server, &s.codec, max_n[:], {&s.sw}, 1) { return false }
	if !Netsync.client_init(&s.client, &s.codec, max_n[:], {&s.cw}) {
		Netsync.server_destroy(&s.server)
		return false
	}
	s.opened += {.Sides}
	max_pred := [1]int{1}
	if !Netsync.client_predict(&s.client, {&s.cmove}, max_pred[:], pred_client_step, s) { return false }
	kp, ok := crypto.keypair_generate()
	ok or_return
	cfg := endpoint.Config {
		security   = .Encrypted,
		build_hash = s.codec.build_hash,
		channels   = Netsync.CHANNELS[:],
		max_conns  = 1,
		user       = s,
	}
	cfg.transport.log = Netsync.engine_log
	cfg.transport.backend = .Ring
	scfg, ccfg := cfg, cfg
	scfg.role, scfg.keypair, scfg.on_event = .Server, kp, pred_server_events
	ccfg.role, ccfg.server_public, ccfg.on_event = .Client, kp.public, pred_client_events
	// The handshake runs with the loss off; pred_case turns it on once connected.
	cond := transport.Conditioner_Config {
		enabled   = true,
		jitter_ns = PRED_JITTER_NS,
		seed      = seed,
	}
	transport.ring_link_init(&s.link, 1024, transport.MTU_DEFAULT, context.allocator) or_return
	s.opened += {.Link}
	scfg.transport.cond, scfg.transport.link, scfg.transport.side = cond, &s.link, 0
	cond.seed = seed ~ 0xabcdef
	ccfg.transport.cond, ccfg.transport.link, ccfg.transport.side = cond, &s.link, 1
	endpoint.open(&s.se, scfg, context.allocator) or_return
	s.opened += {.Server}
	endpoint.open(&s.ce, ccfg, context.allocator) or_return
	s.opened += {.Client}
	return endpoint.connect(&s.ce, {}, nil, s.now)
}

pred_sim_close :: proc(s: ^Pred_Sim) {
	if .Client in s.opened { endpoint.close(&s.ce, s.now) }
	if .Server in s.opened { endpoint.close(&s.se, s.now) }
	if .Link in s.opened { transport.ring_link_destroy(&s.link, context.allocator) }
	if .Sides in s.opened {
		Netsync.server_destroy(&s.server)
		Netsync.client_destroy(&s.client)
	}
	if .Worlds in s.opened {
		delete(s.sw)
		delete(s.cw)
		delete(s.drawn)
	}
}

// One server tick: the client's connection gets its ship, owned to it; the ship steps from the
// client's input for the tick, knocked aside every PRED_KNOCK ticks up to PRED_TICKS; then
// capture and send.
pred_server_tick :: proc(s: ^Pred_Sim) {
	endpoint.poll(&s.se, s.now)
	conn := s.server.live[0]
	if s.server.is_live[0] && !s.spawned {
		id, ok := codec.server_spawn(&s.server.snap, 0)
		if !ok || !Netsync.set_owned(&s.server, conn, 0, id) { s.bad += 1 }
		s.ship, s.spawned = id, true
	}
	tick := s.server.snap.tick + 1
	if s.spawned {
		Netsync.server_input(&s.server, conn, tick, {&s.smove})
		pred_ship_step(s.sw, s.ship, s.smove)
		if tick % PRED_KNOCK == 0 && tick <= PRED_TICKS {
			s.sw.pos[s.ship].x += PRED_KNOCK_X
			s.knocks += 1
		}
	}
	if !Netsync.server_tick(&s.server, &s.se, s.now) { s.bad += 1 }
	endpoint.flush(&s.se, s.now)
}

// One client frame: snapshots apply and reconcile in the poll; the ship is predicted once it is
// present; the stick is set for the next tick, the ticks due run, and the ship draws.
pred_client_frame :: proc(s: ^Pred_Sim) {
	endpoint.poll(&s.ce, s.now)
	if !s.client.connected {
		endpoint.flush(&s.ce, s.now) // the handshake
		return
	}
	if s.spawned && s.client.snap.newest != 0 && codec.id_has(codec.client_present(&s.client.snap, 0), s.ship) && !codec.predict_has(&s.client.pred, 0, s.ship) {
		if !Netsync.predict_add(&s.client, 0, s.ship) { s.bad += 1 }
	}
	t := f32(s.client.clock.tick + 1)
	s.cmove.stick = {math.sin(t * 0.021), math.cos(t * 0.013)} if s.steering else {}
	ticks, ok := Netsync.client_frame(&s.client, &s.ce, s.now)
	if !ok && s.client.clock.tick != 0 { s.bad += 1 }
	Netsync.client_draw(&s.client, {&s.drawn})
	endpoint.flush(&s.ce, s.now)
	if !codec.predict_has(&s.client.pred, 0, s.ship) { return }
	pos, drawn := s.cw.pos[s.ship], s.drawn.pos[s.ship]
	if s.measured {
		motion := f32(ticks) * PRED_SPEED * math.SQRT_TWO / 60
		raw := linalg.length(pos - s.last_pos) - motion
		if raw > 0.5 { s.raw_jumps += 1 }
		s.raw_over = max(s.raw_over, raw)
		s.draw_over = max(s.draw_over, linalg.length(drawn - s.last_draw) - motion)
	}
	s.measured = s.client.pred.stats.ticks > PRED_SETTLE
	s.last_pos, s.last_draw = pos, drawn
}

// Runs the server's ticks and the client's frames in time order until the server's tick `until`.
pred_run :: proc(s: ^Pred_Sim, until: u32) {
	for s.server.snap.tick < until {
		if s.next_frame < s.next_tick {
			s.now = s.next_frame
			pred_client_frame(s)
			s.next_frame += PRED_FRAME_NS
		} else {
			s.now = s.next_tick
			pred_server_tick(s)
			s.next_tick += NET_TICK_NS
		}
	}
}

net_case_predict :: proc() -> (string, bool) {
	s := new(Pred_Sim)
	defer free(s)
	defer pred_sim_close(s)
	if !pred_sim_open(s, 7) { return "predict: open refused", false }
	pred_run(s, 30)
	if !s.client.connected { return "predict: no connection", false }
	transport.conditioner_set_rates(&s.se.t, 100, 0)
	transport.conditioner_set_rates(&s.ce.t, 100, 0)
	pred_run(s, PRED_TICKS)
	// The loss stops and the ship rests: the server's last inputs are the rest, and the
	// prediction and what draws land on the server's ship.
	transport.conditioner_set_rates(&s.se.t, 0, 0)
	transport.conditioner_set_rates(&s.ce.t, 0, 0)
	s.steering = false
	pred_run(s, PRED_TICKS + 180)
	ps, cl := s.client.pred.stats, s.client.clock.stats
	exact := s.cw.pos[s.ship] == s.sw.pos[s.ship]
	settled := linalg.length(s.drawn.pos[s.ship] - s.cw.pos[s.ship]) < 1e-3
	ok :=
		s.bad == 0 &&
		s.knocks == PRED_TICKS / PRED_KNOCK &&
		ps.mispredicts >= s.knocks &&
		s.raw_jumps >= s.knocks &&
		s.draw_over < 0.25 &&
		ps.too_far == 0 &&
		exact &&
		settled
	line := fmt.tprintf(
		"predict %s (ticks %d, knocks %d, checks %d, mispredicts %d, replayed %d, too far %d, resets %d, state jumps %d up to %.3f, drawn up to %.3f past the motion, clock jumps %d, exact %v, settled %v)",
		"ok" if ok else "FAIL",
		ps.ticks,
		s.knocks,
		ps.checks,
		ps.mispredicts,
		ps.replayed,
		ps.too_far,
		ps.resets,
		s.raw_jumps,
		s.raw_over,
		s.draw_over,
		cl.jumps,
		exact,
		settled,
	)
	return line, ok
}
