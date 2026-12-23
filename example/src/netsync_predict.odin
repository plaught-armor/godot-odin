// Client prediction through godot/Netsync: a client flies its own ship over the Ring link at 10%
// loss both ways and 50 ms of jitter, the server owning it to the client (set_owned) and knocking
// it aside every PRED_KNOCK ticks, which the client cannot predict. The client runs its frames at
// about 143 Hz, PRED_FRAME_NS apart, against the server's 60 Hz ticks. Each knock is a correction
// that moves the predicted state at once; what client_draw gives must glide instead. Then the
// loss stops and the ship rests, and the prediction must land on the server's state exactly.
// Every misprediction must have a cause in the ticks it judges: a knock, or a tick the server
// stepped from a repeated input (inputs_for not fresh) that differs from the client's. Repeats in a
// row fall in one misprediction. A misprediction with no cause is a determinism bug and fails the
// case, and so does one whose ship was where the server had it, or a ship elsewhere with none (an
// input may differ by too little to move the ship one step of its codec: no cause, counted apart).
// The snapshot headers must carry the server's input slack.
// net_case_restart replaces the server mid-game with a new one, which the client reconnects to.
// net_case_limit runs both sides up to the last tick there is and past it.
// src/gen_pred_codec.odin is the codec (tools/codecgen, build.sh checks it is current).
package example

import "base:intrinsics"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strings"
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

// The n-th message a side sends in net_case_limit.
Pred_Note :: struct {
	n: u32,
}

PRED_SHIPS :: 4
PRED_SPEED :: 6 // units a second at full stick
PRED_FRAME_NS :: 7_000_000
PRED_KNOCK :: 150 // ticks between the server's knocks
PRED_KNOCK_X :: 2
PRED_TICKS :: 900
PRED_SETTLE :: 120 // ticks after the join before steps are measured
PRED_JITTER_NS :: 50_000_000
PRED_LOG :: PRED_TICKS + 256 // ticks logged per side, past the rest phase and the client's lead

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
	idle_until: i64, // until this host time the server polls its endpoint but runs no tick
	ship:      u32,
	spawned:   bool,
	steering:  bool, // the client moves its stick; false once the ship is to rest
	hand:      proc(s: ^Pred_Sim) -> [2]f32, // the client's stick for the next tick, in place of the steering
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
	origin:    u32, // the tick the server started after: the logs below hold tick t at t - origin
	noted_s:   u32, // Pred_Notes the server got, the client got: each the next one, or bad
	noted_c:   u32,
	// Per tick, for the cause of each misprediction: the server's input and whether it was fresh
	// (inputs_for) or a repeat, its knocks, whether it had received any input; the client's input
	// as its live step saw it.
	sin, cin:   [PRED_LOG][2]f32,
	cset:       [PRED_LOG]bool,
	repeat:     [PRED_LOG]bool,
	knocked:    [PRED_LOG]bool,
	held:       [PRED_LOG]bool,
	// The ship after each tick's step, the server's and the client's last one of that tick.
	spos, cpos: [PRED_LOG][3]f32,
	// Each compared snapshot T judges the ticks after base (the last tick the prediction took the
	// server's state at) up to T: it must mispredict if and only if the two ships differ at T in
	// the codec's steps, and then one of those ticks was knocked or stepped from another input than
	// the client's.
	base:       u32,
	knock_w:    int, // mispredicts with a knock in their ticks
	input_w:    int, // mispredicts with no knock, a repeated input differing from the client's
	unexplained: int, // mispredicts with no cause, or of a ship that was right
	missed:     int, // no mispredict, of a ship that was wrong
	diff_small: int, // repeated inputs differing from the client's that left the ship right
	fresh_diff: int, // fresh inputs differing from the client's: a codec or capture bug
	same_rep:   int, // repeated inputs equal to the client's: no cause
	diff_rep:   int, // repeated inputs differing from the client's
	diff_in_w:  int, // of those, in the ticks of a misprediction
	diff_taken: int, // of those, in ticks the prediction took the server's state over uncompared
	                 // (a snapshot ahead of it): with diff_in_w all of them, none slip by
	slack_seen: int, // snapshots applied that the server encoded once it held an input
	slack_none: int, // of those, with SLACK_NONE in the header
	// net_case_restart: the server endpoint's config, to open it again; whether the client is to
	// connect again once it finds the old connection dead; and, by id, what the first snapshot of
	// the new connection despawned and spawned.
	scfg:       endpoint.Config,
	rejoin:     bool,
	first:      bool, // that snapshot has not applied yet
	gone, came: u32,
}

pred_ship_step :: proc "contextless" (ships: #soa[]Pred_Ship, id: u32, mv: Pred_Move) {
	ships.pos[id] += [3]f32{mv.stick.x, 0, mv.stick.y} * (PRED_SPEED / 60.0)
}

pred_client_step :: proc(user: rawptr, tick: u32, replay: bool) {
	s := (^Pred_Sim)(user)
	at := tick - s.origin
	if at >= PRED_LOG {
		s.bad += 1
	} else if !replay {
		s.cin[at], s.cset[at] = s.cmove.stick, true
	} else if !s.cset[at] || s.cin[at] != s.cmove.stick {
		s.bad += 1 // a replay must step from the input the live step took
	}
	if codec.predict_has(&s.client.pred, 0, s.ship) { pred_ship_step(s.cw, s.ship, s.cmove) }
	if at < PRED_LOG { s.cpos[at] = s.cw.pos[s.ship] }
}

// A position in the steps of Pred_Ship.pos, as the codec sends it.
pred_steps :: proc(pos: [3]f32) -> (k: [3]u32) {
	for x, c in pos { k[c], _ = codec.quant_f32(x, -4096, 1000, 8192000, false) }
	return
}

// Counts the inbox's notes; one that is not the next is bad.
pred_note :: proc(s: ^Pred_Sim, ib: ^Netsync.Inbox, noted: ^u32) {
	for m in Netsync.inbox(ib, Pship_Msg) {
		if m.(Pred_Note).n != noted^ { s.bad += 1 }
		noted^ += 1
	}
}

pred_server_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	s := (^Pred_Sim)(user)
	Netsync.server_event(&s.server, ev)
	pred_note(s, &s.server.inbox, &s.noted_s)
}

pred_client_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	s := (^Pred_Sim)(user)
	before := s.client.pred.stats
	_, applied := Netsync.client_event(&s.client, ev)
	pred_note(s, &s.client.inbox, &s.noted_c)
	if !applied { return }
	if s.first {
		s.first = false
		for id in s.client.snap.events[0].despawned { s.gone |= 1 << id }
		for id in s.client.snap.events[0].spawned { s.came |= 1 << id }
	}
	tt := s.client.snap.newest
	at := tt - s.origin
	if at >= PRED_LOG {
		s.bad += 1
		return
	}
	if s.held[at] {
		s.slack_seen += 1
		s.slack_none += int(s.client.snap.slack == codec.SLACK_NONE)
	}
	after := s.client.pred.stats
	knock, differ := false, 0
	for t := s.base - s.origin + 1; t <= at; t += 1 {
		knock ||= s.knocked[t]
		differ += int(s.cset[t] && s.sin[t] != s.cin[t])
	}
	if after.ahead > before.ahead || after.too_far > before.too_far || after.forced > before.forced { s.diff_taken += differ }
	if after.checks > before.checks {
		input := differ > 0
		got := after.mispredicts > before.mispredicts
		same := pred_steps(s.spos[at]) == pred_steps(s.cpos[at])
		if got { s.diff_in_w += differ } else { s.diff_small += differ }
		switch {
		case got && same:  s.unexplained += 1
		case got && knock: s.knock_w += 1
		case got && input: s.input_w += 1
		case got:          s.unexplained += 1
		case !same:        s.missed += 1
		}
	}
	if after.checks > before.checks || after.ahead > before.ahead || after.too_far > before.too_far || after.forced > before.forced {
		s.base = tt
	}
}

pred_sim_open :: proc(s: ^Pred_Sim, seed: u64, latency_ns: i64 = 0, jitter_ns: i64 = PRED_JITTER_NS) -> bool {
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
		build_hash = Netsync.build_hash(&s.codec, max_n[:]),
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
		enabled    = true,
		latency_ns = latency_ns,
		jitter_ns  = jitter_ns,
		seed       = seed,
	}
	transport.ring_link_init(&s.link, 1024, transport.MTU_DEFAULT, context.allocator) or_return
	s.opened += {.Link}
	scfg.transport.cond, scfg.transport.link, scfg.transport.side = cond, &s.link, 0
	s.scfg = scfg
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
// capture and send. Past the last tick the ship stands and the server's tick must be refused.
pred_server_tick :: proc(s: ^Pred_Sim) {
	endpoint.poll(&s.se, s.now)
	if s.now < s.idle_until {
		endpoint.flush(&s.se, s.now)
		return
	}
	conn := s.server.live[0]
	if s.server.is_live[0] && !s.spawned {
		id, ok := codec.server_spawn(&s.server.snap, 0)
		if !ok || !Netsync.set_owned(&s.server, conn, 0, id) { s.bad += 1 }
		s.ship, s.spawned = id, true
	}
	if s.server.snap.tick == max(u32) {
		if Netsync.server_tick(&s.server, &s.se, s.now) { s.bad += 1 }
		endpoint.flush(&s.se, s.now)
		return
	}
	tick := s.server.snap.tick + 1
	if s.spawned {
		fresh := Netsync.server_input(&s.server, conn, tick, {&s.smove})
		pred_ship_step(s.sw, s.ship, s.smove)
		knock := tick % PRED_KNOCK == 0 && tick <= PRED_TICKS
		if knock {
			s.sw.pos[s.ship].x += PRED_KNOCK_X
			s.knocks += 1
		}
		if at := tick - s.origin; at < PRED_LOG {
			s.spos[at] = s.sw.pos[s.ship]
			s.sin[at], s.repeat[at], s.knocked[at] = s.smove.stick, !fresh, knock
			s.held[at] = s.server.inputs[conn.index].newest != 0 // any input received, late ones too
		} else {
			s.bad += 1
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
		if s.rejoin && endpoint.connect(&s.ce, {}, nil, s.now) {
			s.rejoin, s.first = false, true
			// The new server counts its ticks from 1. Not before: the old one's last snapshots, in
			// flight when it went, are still checked against its log.
			s.cin, s.cset, s.cpos, s.base = {}, {}, {}, 0
			s.sin, s.spos, s.repeat, s.knocked, s.held = {}, {}, {}, {}, {}
		}
		endpoint.flush(&s.ce, s.now) // the handshake
		return
	}
	if s.spawned && s.client.snap.newest != 0 && codec.id_has(codec.client_present(&s.client.snap, 0), s.ship) && !codec.predict_has(&s.client.pred, 0, s.ship) {
		if !Netsync.predict_add(&s.client, 0, s.ship) { s.bad += 1 }
	}
	t := f32(s.client.clock.tick + 1 - s.origin)
	s.cmove.stick = {math.sin(t * 0.021), math.cos(t * 0.013)} if s.steering else {}
	if s.hand != nil { s.cmove.stick = s.hand(s) }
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
	for s.server.snap.tick < until { pred_step(s) }
}

// The server's next tick or the client's next frame, whichever is due first.
pred_step :: proc(s: ^Pred_Sim) {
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

PRED_STALL_AT :: 300 // the tick at which the server of net_case_stall stands still
PRED_STALL_NS :: 8_000_000_000 // of a server that does nothing: short of the endpoints' timeout
PRED_IDLE_NS :: 20_000_000_000 // of one that polls but runs no tick: past Netsync.ACK_LIMIT_S
PRED_STALL_RUN :: 420 // ticks run after it, the last 120 with the ship at rest

// A server that stands still at a round trip of 300 ms, then goes on: for 8 s with its whole host,
// and for 20 s while it still polls, so the connection stays up. The client's clock stops
// PRED_RING - 1 ticks in and jumps back once the server runs again; it acks every snapshot also
// while the jumps run no tick, so the server takes none for lost, sends no full and drops nobody.
// The clock has settled and the ship lands on the server's.
net_case_stall :: proc() -> (string, bool) {
	line1, ok1 := pred_stall(PRED_STALL_NS, false)
	line2, ok2 := pred_stall(PRED_IDLE_NS, true)
	return fmt.tprintf("stall %s (8 s: %s; 20 s, polling: %s)", "ok" if ok1 && ok2 else "FAIL", line1, line2), ok1 && ok2
}

pred_stall :: proc(stall_ns: i64, polls: bool) -> (string, bool) {
	s := new(Pred_Sim)
	defer free(s)
	defer pred_sim_close(s)
	if !pred_sim_open(s, 7, 150_000_000, 0) { return "open refused", false }
	pred_run(s, PRED_SETTLE)
	if !s.client.connected { return "no connection", false }
	// A frame is shorter than a tick, so each tick run is one input packet. Only an ack in a jump
	// adds to them, one a snapshot.
	taken, ran := &s.server.inputs[s.server.live[0].index].stats.packets, &s.client.clock.stats.ticks
	extra := taken^ - ran^
	pred_run(s, PRED_STALL_AT)
	extra = taken^ - ran^ - extra
	peer := &s.server.peers[s.server.live[0].index]
	lost, fulls := peer.stats.fate_lost, peer.stats.fulls
	held := s.client.clock.stats.stalled
	acks := taken^ - ran^
	if polls { s.idle_until = s.next_tick + stall_ns } else { s.next_tick += stall_ns }
	pred_run(s, PRED_STALL_AT + 1)
	lead := int(s.client.clock.tick) - int(s.server.snap.tick)
	pred_run(s, PRED_STALL_AT + PRED_STALL_RUN - 120)
	s.steering = false
	pred_run(s, PRED_STALL_AT + PRED_STALL_RUN)
	cl := &s.client.clock
	lost, fulls = peer.stats.fate_lost - lost, peer.stats.fulls - fulls
	held = cl.stats.stalled - held
	acks = taken^ - ran^ - acks
	exact := s.cw.pos[s.ship] == s.sw.pos[s.ship]
	ok :=
		s.bad == 0 &&
		s.client.connected &&
		s.server.cut == 0 &&
		lost == 0 &&
		fulls == 0 &&
		held > codec.CLOCK_JUMP && // more than one jump, so ticks passed with no input to carry an ack
		abs(extra) <= 2 &&
		acks > 0 &&
		acks <= held + 2 &&
		lead < 100 &&
		abs(cl.err) <= 1 &&
		!cl.jumping &&
		exact
	return fmt.tprintf(
		"lead %d, %d ticks held in jumps, %d acks in them, %d extra packets before, %d dropped, snapshots taken for lost %d, fulls %d, cut %d, clock error %d, jumping %v, exact %v, bad %d",
		lead, held, acks, extra, cl.stats.lagged, lost, fulls, s.server.cut, cl.err, cl.jumping, exact, s.bad,
	), ok
}

// Seeds of the two cases below. Those past the first of each lose the ship's last change before
// it rests (8, 15, 20; 3, 5) or a packet whose repeated input moves the ship less than one step (31).
PRED_SEEDS :: [?]u64{7, 8, 15, 20, 31}
RESTART_SEEDS :: [?]u64{11, 3, 5, 31}

// A line for every seed, all of which must pass.
pred_seeds :: proc(seeds: []u64, run: proc(seed: u64) -> (string, bool)) -> (string, bool) {
	b := strings.builder_make(context.temp_allocator)
	all := true
	for seed, i in seeds {
		line, ok := run(seed)
		all = all && ok
		fmt.sbprintf(&b, "%sseed %d: %s", "\n  " if i > 0 else "", seed, line)
	}
	return strings.to_string(b), all
}

net_case_predict :: proc() -> (string, bool) {
	seeds := PRED_SEEDS
	return pred_seeds(seeds[:], predict_seed)
}

predict_seed :: proc(seed: u64) -> (string, bool) {
	s := new(Pred_Sim)
	defer free(s)
	defer pred_sim_close(s)
	if !pred_sim_open(s, seed) { return "predict: open refused", false }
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
	for t in 1 ..< PRED_LOG {
		if !s.cset[t] { continue }
		differ := s.sin[t] != s.cin[t]
		if !s.repeat[t] {
			s.fresh_diff += int(differ)
		} else if differ {
			s.diff_rep += 1
		} else {
			s.same_rep += 1
		}
	}
	exact := s.cw.pos[s.ship] == s.sw.pos[s.ship]
	settled := linalg.length(s.drawn.pos[s.ship] - s.cw.pos[s.ship]) < 1e-3
	ok :=
		s.bad == 0 &&
		s.knocks == PRED_TICKS / PRED_KNOCK &&
		ps.mispredicts == s.knock_w + s.input_w &&
		s.knock_w == s.knocks &&
		s.unexplained == 0 &&
		s.missed == 0 &&
		s.fresh_diff == 0 &&
		s.diff_in_w + s.diff_taken + s.diff_small == s.diff_rep &&
		s.slack_seen > 0 &&
		s.slack_none == 0 &&
		s.raw_jumps >= s.knocks &&
		s.draw_over < 0.25 &&
		ps.too_far == 0 &&
		ps.forced == 0 &&
		ps.resets == 0 &&
		exact &&
		settled
	line := fmt.tprintf(
		"predict %s (ticks %d, knocks %d, checks %d, mispredicts %d = %d knocked + %d repeated input, unexplained %d, missed %d, repeats %d differing (%d in mispredicted ticks, %d taken over, %d too small to show) + %d equal, fresh differing %d, slack set %d of %d, replayed %d, too far %d, resets %d, state jumps %d up to %.3f, drawn up to %.3f past the motion, clock jumps %d, exact %v, settled %v)",
		"ok" if ok else "FAIL",
		ps.ticks,
		s.knocks,
		ps.checks,
		ps.mispredicts,
		s.knock_w,
		s.input_w,
		s.unexplained,
		s.missed,
		s.diff_rep,
		s.diff_in_w,
		s.diff_taken,
		s.diff_small,
		s.same_rep,
		s.fresh_diff,
		s.slack_seen - s.slack_none,
		s.slack_seen,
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

PRED_LIFE :: 260 // ticks the first server of net_case_restart runs
PRED_REJOIN :: 700 // ticks of the second by which the client is back: the timeout is 600 of them

// A server replaced mid-game: the first runs PRED_LIFE ticks with the client's ship (id 0) and
// three ships at rest, then is gone without a word, and a new one with fresh ticks opens in its
// place with another ship 0 and one ship at rest. The client times out, connects again and keeps the
// old ships until the new server's first snapshot, which despawns all four and spawns the two. Its
// ship was predicted throughout, and must be again: no misprediction without a cause, and
// the server's state exactly once the loss stops and the ship rests.
net_case_restart :: proc() -> (string, bool) {
	seeds := RESTART_SEEDS
	return pred_seeds(seeds[:], restart_seed)
}

restart_seed :: proc(seed: u64) -> (string, bool) {
	s := new(Pred_Sim)
	defer free(s)
	defer pred_sim_close(s)
	if !pred_sim_open(s, seed) { return "restart: open refused", false }
	pred_run(s, 30)
	if !s.client.connected { return "restart: no connection", false }
	for id in 1 ..< u32(PRED_SHIPS) {
		got, ok := codec.server_spawn(&s.server.snap, 0)
		if !ok || got != id { return "restart: spawn refused", false }
		s.sw.pos[id] = {f32(id), 1, 0}
	}
	transport.conditioner_set_rates(&s.se.t, 100, 0)
	transport.conditioner_set_rates(&s.ce.t, 100, 0)
	pred_run(s, PRED_LIFE)
	before := intrinsics.count_ones(codec.client_present(&s.client.snap, 0)[0])
	ticks, far := s.client.pred.stats.ticks, s.client.pred.stats.too_far

	// All of the server's last packets are lost, its disconnects too: a crash.
	s.opened -= {.Server}
	transport.conditioner_set_rates(&s.se.t, 1000, 0)
	endpoint.close(&s.se, s.now)
	Netsync.server_destroy(&s.server)
	max_n := [1]int{PRED_SHIPS}
	if !Netsync.server_init(&s.server, &s.codec, max_n[:], {&s.sw}, 1) {
		s.opened -= {.Sides}
		Netsync.client_destroy(&s.client)
		return "restart: server refused", false
	}
	if !endpoint.open(&s.se, s.scfg, context.allocator) { return "restart: endpoint refused", false }
	s.opened += {.Server}
	transport.conditioner_set_rates(&s.ce.t, 0, 0)
	s.spawned, s.rejoin = false, true
	s.sw.pos[0], s.sw.pos[1] = {100, 0, 50}, {-7, 2, 3}
	pred_run(s, 2)
	unaware := s.client.connected // no disconnect reached it
	for s.server.snap.tick < PRED_REJOIN && !s.spawned { pred_run(s, s.server.snap.tick + 1) }
	joined := s.server.snap.tick
	if !s.spawned || s.ship != 0 { return fmt.tprintf("restart: no connection to the new server by tick %d", joined), false }
	if id, ok := codec.server_spawn(&s.server.snap, 0); !ok || id != 1 { return "restart: second spawn refused", false }
	pred_run(s, joined + 20)
	transport.conditioner_set_rates(&s.se.t, 100, 0)
	transport.conditioner_set_rates(&s.ce.t, 100, 0)
	pred_run(s, joined + 200)
	transport.conditioner_set_rates(&s.se.t, 0, 0)
	transport.conditioner_set_rates(&s.ce.t, 0, 0)
	s.steering = false
	pred_run(s, joined + 380)

	present := codec.client_present(&s.client.snap, 0)[0]
	ps := s.client.pred.stats
	exact := s.cw.pos[0] == s.sw.pos[0] && s.cw.pos[1] == s.sw.pos[1]
	settled := linalg.length(s.drawn.pos[0] - s.cw.pos[0]) < 1e-3
	lead := i64(s.client.clock.tick) - i64(s.server.snap.tick)
	ok :=
		s.bad == 0 &&
		before == PRED_SHIPS &&
		unaware &&
		s.gone == 0b1111 &&
		s.came & 1 == 1 &&
		present == 0b11 &&
		s.unexplained == 0 &&
		s.missed == 0 &&
		ps.too_far == far &&
		ps.ticks > ticks + 200 &&
		lead > 0 && lead < 30 &&
		exact &&
		settled
	line := fmt.tprintf(
		"restart %s (ships %d before, joined the new server at its tick %d, first snapshot despawned %4b spawned %4b, present %4b, ticks predicted %d then %d, lead %d, mispredicts %d, unexplained %d, missed %d, too far %d, exact %v, settled %v, bad %d)",
		"ok" if ok else "FAIL",
		before,
		joined,
		s.gone,
		s.came,
		present,
		ticks,
		ps.ticks - ticks,
		lead,
		ps.mispredicts,
		s.unexplained,
		s.missed,
		ps.too_far - far,
		exact,
		settled,
		s.bad,
	)
	return line, ok
}

PRED_LIMIT_RUN :: 400 // ticks net_case_limit runs up to the last one
PRED_LIMIT_REST :: 60 // of those, the last ones, with the ship at rest and messages queued
PRED_LIMIT_PAST :: 100 // ticks' time it goes on after

// A server PRED_LIMIT_RUN ticks short of the last tick, max(u32), at 10% loss. Both sides run up
// to it and end there, each with one error, the client first. The server takes the client's inputs
// up to the end, but for the few that are lost, and the ship ends where the server has it. The
// connection stays up past the end: each side queues a message every 10 ticks' time from
// PRED_LIMIT_REST ticks before the end to well past it, and every one arrives, once and in order.
net_case_limit :: proc() -> (string, bool) {
	s := new(Pred_Sim)
	defer free(s)
	defer pred_sim_close(s)
	if !pred_sim_open(s, 7) { return "limit: open refused", false }
	s.origin = max(u32) - PRED_LIMIT_RUN
	s.base = s.origin
	snap := &s.server.snap
	snap.tick = s.origin
	snap.ring[s.origin % codec.SNAP_RING].tick = s.origin
	pred_run(s, s.origin + 30)
	if !s.client.connected { return "limit: no connection", false }
	transport.conditioner_set_rates(&s.se.t, 100, 0)
	transport.conditioner_set_rates(&s.ce.t, 100, 0)
	pred_run(s, max(u32) - PRED_LIMIT_REST)
	s.steering = false
	sent, late := u32(0), u32(0)
	client_first := false
	next := s.now
	for end := s.now + (PRED_LIMIT_REST + PRED_LIMIT_PAST) * NET_TICK_NS; s.now < end; {
		if s.now >= next && s.now < end - 40 * NET_TICK_NS {
			m := Pship_Msg(Pred_Note{sent})
			if !Netsync.server_msg(&s.server, &s.se, s.server.live[0], &m, s.now) { s.bad += 1 }
			if !Netsync.client_msg(&s.client, &s.ce, &m, s.now) { s.bad += 1 }
			sent += 1
			late += u32(snap.tick == max(u32))
			next += 10 * NET_TICK_NS
		}
		pred_step(s)
		client_first ||= s.client.clock.tick == max(u32) && snap.tick < max(u32)
	}
	ps := s.client.pred.stats
	behind := max(u32) - s.client.snap.newest
	repeats := 0
	for t in PRED_LIMIT_RUN - PRED_LIMIT_REST ..< PRED_LIMIT_RUN { repeats += int(s.repeat[t + 1]) }
	exact := s.cw.pos[s.ship] == s.sw.pos[s.ship]
	moved := linalg.length(s.sw.pos[s.ship]) > 1
	ok :=
		s.bad == 0 &&
		s.unexplained == 0 &&
		s.missed == 0 &&
		snap.tick == max(u32) &&
		s.client.clock.tick == max(u32) &&
		client_first &&
		behind < 8 &&
		s.client.connected &&
		s.server.is_live[0] &&
		ps.checks > PRED_LIMIT_RUN / 2 &&
		repeats < PRED_LIMIT_REST / 4 &&
		exact &&
		moved &&
		late > 0 &&
		s.noted_s == sent &&
		s.noted_c == sent
	return fmt.tprintf(
			"limit %s (server ended at %d, client at %d, first %v, its newest snapshot %d behind; %d checks, %d inputs repeated of the last %d, exact %v; messages: %d each way, %d after the end, server got %d, client got %d; bad %d, no cause %d, missed %d)",
			"ok" if ok else "FAIL",
			snap.tick,
			s.client.clock.tick,
			client_first,
			behind,
			ps.checks,
			repeats,
			PRED_LIMIT_REST,
			exact,
			sent,
			late,
			s.noted_s,
			s.noted_c,
			s.bad,
			s.unexplained,
			s.missed,
		),
		ok
}
