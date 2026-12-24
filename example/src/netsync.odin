// Tests for godot/Netsync over package wire: a server and a client Endpoint on wire's in-process
// Ring backend, with its conditioner losing, duplicating and reordering datagrams; entities
// spawning and despawning; a late joiner at 50% loss; culling and a byte budget; a 100k-case fuzz of mutated packets against a
// client of the generated codec (src/gen_codec.odin); one-off messages echoed at 20% loss, on the
// Ring and over io_uring sockets through the conditioner with 300 ms of jitter; message edges over
// io_uring (a full batch, a max-length message, refused batches); and real UDP on 127.0.0.1 in
// both security modes. The client is a spectator there: its input packets carry only its acks;
// src/netsync_predict.odin adds a client that predicts its own ship at 10% loss.
// wire's own tests cover its transport, handshake, channels and snapshot cases, bad acks among
// them. Bag.netsync_check runs these.
package example

import "base:intrinsics"
import "core:fmt"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:time"
import "../../godot"
import "../../godot/Netsync"
import "wire:transport"
import "wire:crypto"
import "wire:endpoint"
import "wire:codec"

Net_Kind :: enum u8 {
	Walker,
	Flyer,
	Swimmer,
}

// The synced state of one entity. src/gen_codec.odin is its codec (tools/codecgen, a fixed seed
// so the file is the same at every commit; build.sh checks it is current).
Net_Unit :: struct {
	pos:   godot.Vector3 `wire:"min=-4096,max=4096,q=0.01"`,
	hp:    f32 `wire:"min=0,max=1000,q=0.5"`,
	kind:  Net_Kind,
	alive: bool,
}

// One-off messages, for net_case_messages; src/gen_codec.odin is their codec too (--message).
Net_Buy :: struct {
	item:  u16 `wire:"min=0,max=999"`,
	count: u8  `wire:"min=1,max=99"`,
}

Net_Say :: struct {
	text: string `wire:"max=120"`,
}

NET_MAX_ENTITIES :: 1024
NET_WORDS :: NET_MAX_ENTITIES / 64

// One side's entities: max_n id slots, and on the server the live ids in spawn order. It must not
// move once net_world_init ran: ptrs points at units.
Net_World :: struct {
	units: #soa[]Net_Unit,
	ptrs:  [1]rawptr,
	max_n: [1]int,
	live:  [dynamic]u32,
}

net_world_init :: proc(w: ^Net_World, max_n: int) {
	w.units = make(#soa[]Net_Unit, max_n)
	w.ptrs = {&w.units}
	w.max_n = {max_n}
}

net_world_destroy :: proc(w: ^Net_World) {
	delete(w.units)
	delete(w.live)
}

Net_Lcg :: struct {
	s: u64,
}

net_next :: proc "contextless" (r: ^Net_Lcg) -> u32 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return u32(r.s >> 33)
}

net_below :: proc "contextless" (r: ^Net_Lcg, n: int) -> int {
	return int(net_next(r)) % n if n > 0 else 0
}

// Spawns or despawns server entities until `n` live (new ones random, the newest despawn first)
// and moves about `moving` percent of them. False when a spawn or despawn was refused (logged).
net_world_step :: proc(s: ^codec.Server, w: ^Net_World, r: ^Net_Lcg, n, moving: int) -> bool {
	kinds := [3]Net_Kind{.Walker, .Flyer, .Swimmer}
	for len(w.live) < n {
		id := codec.server_spawn(s, 0) or_return
		append(&w.live, id)
		w.units[id] = {
			pos   = {f32(net_below(r, 1000)), 0, f32(net_below(r, 1000))},
			hp    = 100,
			kind  = kinds[net_below(r, 3)],
			alive = true,
		}
	}
	for len(w.live) > n {
		codec.server_despawn(s, 0, pop(&w.live)) or_return
	}
	for id in w.live {
		if net_below(r, 100) >= moving { continue }
		u := w.units[id]
		u.pos += {f32(net_below(r, 7)) - 3, 0, f32(net_below(r, 7)) - 3}
		u.hp = max(u.hp - f32(net_below(r, 3)), 0)
		if net_below(r, 8) == 0 { u.alive = !u.alive }
		if net_below(r, 8) == 0 { u.kind = kinds[net_below(r, 3)] }
		w.units[id] = u
	}
	return true
}

NET_HISTORY :: 64

// The server's entities at each of the last NET_HISTORY ticks, to check the client against:
// presence by id, and each present entity's values.
Net_History :: struct {
	tick:    [NET_HISTORY]u32,
	present: [NET_HISTORY][NET_WORDS]u64,
	units:   [NET_HISTORY][dynamic]Net_Unit,
}

net_history_record :: proc(h: ^Net_History, tick: u32, w: ^Net_World) {
	i := tick % NET_HISTORY
	h.tick[i] = tick
	h.present[i] = {}
	resize(&h.units[i], len(w.units))
	for id in w.live {
		h.present[i][id / 64] |= 1 << (id % 64)
		h.units[i][id] = w.units[id]
	}
}

net_same_unit :: proc "contextless" (a, b: Net_Unit) -> bool {
	return a.pos == b.pos && a.hp == b.hp && a.kind == b.kind && a.alive == b.alive
}

// Whether the client holds exactly the server's entities of `tick`: the same ids present, each
// with the same values.
net_history_match :: proc(h: ^Net_History, tick: u32, c: ^codec.Client, w: ^Net_World) -> bool {
	i := tick % NET_HISTORY
	pres := codec.client_present(c, 0)
	if h.tick[i] != tick || pres == nil { return false }
	for j in 0 ..< max(len(pres), NET_WORDS) {
		got := pres[j] if j < len(pres) else 0
		if got != (h.present[i][j] if j < NET_WORDS else 0) { return false }
		for b := got; b != 0; b &= b - 1 {
			id := j * 64 + int(intrinsics.count_trailing_zeros(b))
			if id >= len(w.units) || !net_same_unit(w.units[id], h.units[i][id]) { return false }
		}
	}
	return true
}

// Whether each id the client holds, present or not, is as the server had it at some tick in
// lo..hi: a client lags by design (an id with an op in flight gets no other until its fate is
// known) but never mixes two ticks' fields of one entity.
net_history_held :: proc(h: ^Net_History, lo, hi: u32, c: ^codec.Client, w: ^Net_World) -> bool {
	assert(hi - lo < NET_HISTORY, "netsync: a history window past the ring")
	pres := codec.client_present(c, 0)
	if pres == nil { return false }
	for j in NET_WORDS ..< len(pres) { if pres[j] != 0 { return false } }
	for id in 0 ..< NET_WORDS * 64 {
		j, bit := id / 64, u64(1) << uint(id % 64)
		have := j < len(pres) && pres[j] & bit != 0
		if have && id >= len(w.units) { return false }
		found := false
		for u := lo; u <= hi && !found; u += 1 {
			i := u % NET_HISTORY
			if h.tick[i] != u || (h.present[i][j] & bit != 0) != have { continue }
			found = !have || net_same_unit(w.units[id], h.units[i][id])
		}
		if !found { return false }
	}
	return true
}

// The client's entity count at its newest tick.
net_present_count :: proc(c: ^codec.Client) -> (n: int) {
	for word in codec.client_present(c, 0) { n += int(intrinsics.count_ones(word)) }
	return
}

net_history_destroy :: proc(h: ^Net_History) {
	for i in 0 ..< NET_HISTORY { delete(h.units[i]) }
}

NET_TICK_NS :: 16_666_667

Net_Opened :: enum u8 {
	Worlds,
	Sides,
	Link,
	Server,
	Client,
}

// A server and a client Endpoint, each with its Netsync side and world. Allocate it with new: the
// endpoints, the codec and the worlds must not move once net_sim_open ran.
Net_Sim :: struct {
	codec:   codec.Codec,
	sw, cw:  Net_World,
	server:  Netsync.Server,
	client:  Netsync.Client,
	se, ce:  endpoint.Endpoint,
	link:    transport.Ring_Link,
	sockets: bool, // real sockets on 127.0.0.1, not the Ring link
	jitter:  i64, // the conditioner's jitter, ns
	hist:    Net_History,
	world:   Net_Lcg,
	now:     i64,
	matched: int, // applied snapshots equal to the server's entities of their tick
	// Applied snapshots where some entity lagged its tick: a change or spawn whose packet was lost
	// or is still unacked goes again only once its fate is known, so under loss the client is
	// exact at every applied tick only for what it holds fresh, and converges once the loss stops.
	lagged:  int,
	bad:     int,
	apply:   time.Duration, // the client's time in Netsync.client_event
	opened:  bit_set[Net_Opened],
	heard_s: [dynamic]Net_Msg, // messages the server got, their strings cloned
	heard_c: [dynamic]Net_Msg, // and the client
	echoed:  int, // heard_s sent back to the client
	acks:    Net_Acks,
	claimed: u32, // .Creep: the tick it acked last, and the server's tick then
	crept:   u32,
	joined:  u32, // the server's tick at its Connected event, and at its Disconnected
	left:    u32,
	gone:    int, // Disconnected and Timed_Out events the server's game got
}

// How the client acks: as it should, never, one tick further every 9 s, or as it should but with
// the claim that every packet a despawn came in was lost, but for a full snapshot, or that one too.
// One that claims so in every ack is sent deltas from a tick it denies, refuses them, and gets a
// full once its flight is lost; so these two ack only every SNAP_GAP_BITS' worth of ticks.
Net_Acks :: enum u8 {
	Each,
	None,
	Creep,
	Claim_Lost,
	Claim_Full_Lost,
}

// Keeps the inbox's messages: they live only until the next event.
net_keep :: proc(list: ^[dynamic]Net_Msg, ib: ^Netsync.Inbox) {
	for m in Netsync.inbox(ib, Net_Msg) {
		v := m
		if say, is_say := &v.(Net_Say); is_say { say.text = strings.clone(say.text) }
		append(list, v)
	}
}

net_heard_destroy :: proc(list: ^[dynamic]Net_Msg) {
	for m in list { if say, is_say := m.(Net_Say); is_say { delete(say.text) } }
	delete(list^)
}

net_server_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	s := (^Net_Sim)(user)
	Netsync.server_event(&s.server, ev)
	net_keep(&s.heard_s, &s.server.inbox)
	#partial switch ev.kind {
	case .Connected:
		s.joined = s.server.snap.tick
	case .Disconnected, .Timed_Out:
		s.left = s.server.snap.tick
		s.gone += 1
	}
}

net_client_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	s := (^Net_Sim)(user)
	start := time.tick_now()
	_, applied := Netsync.client_event(&s.client, ev)
	s.apply += time.tick_since(start)
	net_keep(&s.heard_c, &s.client.inbox)
	if !applied { return }
	if net_history_match(&s.hist, s.client.snap.newest, &s.client.snap, &s.cw) { s.matched += 1 } else { s.lagged += 1 }
}

// Opens both sides; the client does not connect yet. loss and dup are per mille, on both ends;
// reorder adds up to 3 ticks of jitter that reorders datagrams, or jitter_ns when it is 0 or more.
// backend .Udp or .Uring: real sockets on 127.0.0.1, with the conditioner only when it has
// something to do; .Ring: the Ring link, always through the conditioner.
net_sim_open :: proc(s: ^Net_Sim, seed: u64, security: endpoint.Security, loss, dup: int, reorder: bool, backend := transport.Backend.Ring, jitter_ns := i64(-1)) -> bool {
	s.world = {seed ~ 0x9e3779b97f4a7c15}
	s.now = 1_000_000_000
	s.sockets = backend != .Ring
	s.jitter = jitter_ns if jitter_ns >= 0 else (3 * NET_TICK_NS if reorder else 0)
	s.codec = net_codec(Netsync.engine_log) or_return
	net_world_init(&s.sw, NET_MAX_ENTITIES)
	net_world_init(&s.cw, NET_MAX_ENTITIES)
	s.opened += {.Worlds}
	if !Netsync.server_init(&s.server, &s.codec, s.sw.max_n[:], s.sw.ptrs[:], 4) { return false }
	if !Netsync.client_init(&s.client, &s.codec, s.cw.max_n[:], s.cw.ptrs[:]) {
		Netsync.server_destroy(&s.server)
		return false
	}
	s.opened += {.Sides}
	kp, ok := crypto.keypair_generate()
	ok or_return
	cfg := endpoint.Config {
		security   = security,
		build_hash = Netsync.build_hash(&s.codec, s.sw.max_n[:]),
		channels   = Netsync.CHANNELS[:],
		max_conns  = 4,
		user       = s,
	}
	cfg.transport.log = Netsync.engine_log
	scfg, ccfg := cfg, cfg
	scfg.role, scfg.keypair, scfg.on_event = .Server, kp, net_server_events
	ccfg.role, ccfg.server_public, ccfg.on_event = .Client, kp.public, net_client_events
	cond := transport.Conditioner_Config {
		enabled       = !s.sockets || loss > 0 || dup > 0 || s.jitter > 0,
		loss_permille = loss,
		dup_permille  = dup,
		jitter_ns     = s.jitter,
		seed          = seed,
	}
	scfg.transport.backend, scfg.transport.cond = backend, cond
	cond.seed = seed ~ 0xabcdef
	ccfg.transport.backend, ccfg.transport.cond = backend, cond
	if s.sockets {
		scfg.transport.bind, ccfg.transport.bind = transport.addr4(127, 0, 0, 1, 0), transport.addr4(127, 0, 0, 1, 0)
	} else {
		transport.ring_link_init(&s.link, 1024, transport.MTU_DEFAULT, context.allocator) or_return
		s.opened += {.Link}
		scfg.transport.link, scfg.transport.side = &s.link, 0
		ccfg.transport.link, ccfg.transport.side = &s.link, 1
	}
	endpoint.open(&s.se, scfg, context.allocator) or_return
	s.opened += {.Server}
	endpoint.open(&s.ce, ccfg, context.allocator) or_return
	s.opened += {.Client}
	// No silent fallback: a socket case runs on the backend it names.
	return s.se.t.backend == backend && s.ce.t.backend == backend
}

net_sim_close :: proc(s: ^Net_Sim) {
	if .Client in s.opened { endpoint.close(&s.ce, s.now) }
	if .Server in s.opened { endpoint.close(&s.se, s.now) }
	if .Link in s.opened { transport.ring_link_destroy(&s.link, context.allocator) }
	if .Sides in s.opened {
		Netsync.server_destroy(&s.server)
		Netsync.client_destroy(&s.client)
	}
	if .Worlds in s.opened {
		net_world_destroy(&s.cw)
		net_world_destroy(&s.sw)
	}
	net_history_destroy(&s.hist)
	net_heard_destroy(&s.heard_s)
	net_heard_destroy(&s.heard_c)
}

net_sim_connect :: proc(s: ^Net_Sim) -> bool {
	to := transport.addr4(127, 0, 0, 1, transport.local(&s.se.t).port) if s.sockets else transport.Addr{}
	return endpoint.connect(&s.ce, to, nil, s.now)
}

// The client, a spectator, polls, sends its ack and flushes; then the server polls, queues an
// echo of each message it got (sent with the next tick), and flushes, at s.now.
net_sim_pump :: proc(s: ^Net_Sim) {
	endpoint.poll(&s.ce, s.now)
	switch s.acks {
	case .Each:
		Netsync.client_send_input(&s.client, &s.ce, nil, s.client.snap.newest, s.now)
	case .None:
	case .Creep:
		if s.client.connected && s.server.snap.tick - s.crept >= 9 * 60 {
			s.claimed += 1
			s.crept = s.server.snap.tick
			pkt := codec.input_client_encode(&s.client.input, {newest = s.claimed})
			if endpoint.send(&s.ce, s.client.conn, Netsync.CHANNEL_INPUT, pkt, s.now) != .Ok { s.bad += 1 }
		}
	case .Claim_Lost, .Claim_Full_Lost:
		c := &s.client.snap
		full := c.newest == s.server.peers[0].full_tick
		// Claims this far apart leave no gap for a delta to name, so the client can read every delta.
		apart := c.newest - s.claimed >= 1 << codec.SNAP_GAP_BITS
		if s.client.connected && c.newest != s.claimed && (s.acks == .Claim_Lost if full else apart && len(c.events[0].despawned) == 0) {
			ack := codec.Ack{newest = c.newest}
			for t in 1 ..= u32(32) {
				if c.newest > t && c.newest - t == s.claimed { ack.mask |= 1 << (t - 1) }
			}
			s.claimed = c.newest
			pkt := codec.input_client_encode(&s.client.input, ack)
			if endpoint.send(&s.ce, s.client.conn, Netsync.CHANNEL_INPUT, pkt, s.now) != .Ok { s.bad += 1 }
		}
	}
	endpoint.flush(&s.ce, s.now)
	endpoint.poll(&s.se, s.now)
	for ; s.echoed < len(s.heard_s); s.echoed += 1 {
		if !Netsync.server_msg(&s.server, &s.se, s.server.live[0], &s.heard_s[s.echoed], s.now) { s.bad += 1 }
	}
	endpoint.flush(&s.se, s.now)
}

// One server tick: the world steps, the server captures and sends, then both sides poll four
// times over the tick's time.
net_sim_tick :: proc(s: ^Net_Sim, n, moving: int) {
	if !net_world_step(&s.server.snap, &s.sw, &s.world, n, moving) || !Netsync.server_tick(&s.server, &s.se, s.now) {
		s.bad += 1
		return
	}
	net_history_record(&s.hist, s.server.snap.tick, &s.sw)
	endpoint.flush(&s.se, s.now)
	for _ in 0 ..< 4 {
		s.now += NET_TICK_NS / 4
		net_sim_pump(s)
	}
}

// Turns loss off and runs `ticks` more ticks; then the world stands still, a tick at a time, each
// drained past the jitter, until the client is on the server's newest tick and matches it, within
// NET_SETTLE ticks. The client refuses a packet reordered behind a newer one, and the server sends
// its ids again only once an ack shows that, so the client converges a few ticks after the last
// change, not on a drain alone.
net_sim_converged :: proc(s: ^Net_Sim, ticks, n, moving: int) -> bool {
	transport.conditioner_set_rates(&s.se.t, 0, 0)
	transport.conditioner_set_rates(&s.ce.t, 0, 0)
	for _ in 0 ..< ticks { net_sim_tick(s, n, moving) }
	for _ in 0 ..< NET_SETTLE {
		net_sim_tick(s, n, 0)
		for _ in 0 ..< 8 + int(s.jitter / NET_TICK_NS) {
			s.now += NET_TICK_NS
			net_sim_pump(s)
		}
		if s.client.snap.newest == s.server.snap.tick && net_history_match(&s.hist, s.client.snap.newest, &s.client.snap, &s.cw) { return true }
	}
	return false
}

NET_SETTLE :: 8

// Ticks until the client's Connected event, at most `limit`.
net_sim_join :: proc(s: ^Net_Sim, n, moving, limit: int) -> (ticks: int, ok: bool) {
	net_sim_connect(s) or_return
	for t in 1 ..= limit {
		net_sim_tick(s, n, moving)
		if s.client.connected { return t, true }
	}
	return limit, false
}

// A sim case's line: its name, verdict and counters.
net_case_line :: proc(name: string, s: ^Net_Sim, ok: bool) -> (string, bool) {
	c, v := s.client.snap.stats, s.server.snap.stats
	line := fmt.tprintf(
		"%s %s (ticks %d, fulls %d, deltas %d, applied %d, matched %d, lagged %d, stale %d, no baseline %d, bad acks %d, snapshot bytes %d, wire bytes %d)",
		name,
		"ok" if ok else "FAIL",
		v.captured,
		v.fulls,
		v.deltas,
		c.applied,
		s.matched,
		s.lagged,
		c.stale,
		c.no_baseline,
		v.bad_acks,
		v.bytes_out,
		s.se.t.stats.tx_bytes + s.ce.t.stats.tx_bytes,
	)
	return line, ok
}

// No loss: one full snapshot, then a delta a tick, each applied and exact.
net_case_lossless :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 1, .Encrypted, 0, 0, false) { return "lossless: open refused", false }
	joined, ok := net_sim_join(s, 256, 10, 20)
	if !ok { return "lossless: no connection", false }
	for _ in 0 ..< 200 { net_sim_tick(s, 256, 10) }
	c, v := s.client.snap.stats, s.server.snap.stats
	ok =
		s.bad == 0 &&
		c.applied >= 200 &&
		s.matched == c.applied &&
		v.fulls == 1 &&
		c.stale + c.malformed + c.no_baseline == 0 &&
		v.bad_acks == 0 &&
		s.server.dropped == 0 &&
		net_sim_converged(s, 1, 256, 10)
	return net_case_line(fmt.tprintf("lossless (connected after %d ticks)", joined), s, ok)
}

// The entity count grows, shrinks, empties and grows again, at 20% loss, 5% duplication and
// reordering, with ids released and taken again. The .Sequenced delta channel drops a reordered or
// duplicated delta before the snapshot sees it, so stale counts only a full snapshot that lands
// after a newer delta; every applied packet must decode, and the client must end converged.
net_case_resize :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 2, .Encrypted, 200, 50, true) { return "resize: open refused", false }
	if _, ok := net_sim_join(s, 64, 10, 200); !ok { return "resize: no connection", false }
	sizes := [?]int{64, 100, 40, 0, 80, 300, 7}
	grew, shrank: int
	for n in sizes {
		for _ in 0 ..< 30 {
			before := net_present_count(&s.client.snap)
			net_sim_tick(s, n, 10)
			after := net_present_count(&s.client.snap)
			if after > before { grew += 1 }
			if after < before { shrank += 1 }
		}
	}
	c := s.client.snap.stats
	ok :=
		s.bad == 0 &&
		grew >= 3 &&
		shrank >= 3 &&
		c.malformed == 0 &&
		net_sim_converged(s, 10, 7, 10)
	return net_case_line(fmt.tprintf("resize (grew %d, shrank %d)", grew, shrank), s, ok)
}

// A client that joins at tick 100 over a 50%-loss link, 512 entities. The handshake runs with the
// loss off (four datagrams at 50% each rarely finish within HANDSHAKE_GIVE_UP_NS); the loss comes
// back the tick the client connects. Its first full snapshot goes reliable and lands within a few
// resends; a delta lands only when all its fragments do. It must sync soon after it connects,
// apply every packet, and end converged once the loss stops.
net_case_late_joiner :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 3, .Encrypted, 500, 0, false) { return "late joiner: open refused", false }
	for _ in 0 ..< 100 { net_sim_tick(s, 512, 10) }
	transport.conditioner_set_rates(&s.se.t, 0, 0)
	transport.conditioner_set_rates(&s.ce.t, 0, 0)
	joined, ok := net_sim_join(s, 512, 10, 60)
	if !ok { return "late joiner: no connection in 60 ticks", false }
	transport.conditioner_set_rates(&s.se.t, 500, 0)
	transport.conditioner_set_rates(&s.ce.t, 500, 0)
	synced := 0
	for t in 1 ..= 300 {
		net_sim_tick(s, 512, 10)
		if synced == 0 && s.client.snap.newest != 0 { synced = t }
	}
	lossy := s.client.snap.stats.applied
	ok = s.bad == 0 && synced != 0 && synced <= 60 && s.client.snap.stats.malformed == 0 && net_sim_converged(s, 10, 512, 10)
	name := fmt.tprintf("late joiner (connected after %d ticks, synced %d after, applied %d of 300 at 50%% loss)", joined, synced, lossy)
	return net_case_line(name, s, ok)
}

// Whether the client holds exactly the server's entities that are relevant to a view at eye of
// radius r (exact distance), in group (ids), or always relevant: those ids present, each with
// the server's values.
net_view_match :: proc(s: ^Net_Sim, eye: [3]f32, r: f32, group: []u32, always: u32) -> bool {
	pres := codec.client_present(&s.client.snap, 0)
	if pres == nil { return false }
	want: [NET_WORDS]u64
	for id in s.sw.live {
		d := ([3]f32)(s.sw.units[id].pos) - eye
		if d.x * d.x + d.y * d.y + d.z * d.z <= r * r || slice.contains(group, id) || id == always {
			want[id >> 6] |= u64(1) << (id & 63)
		}
	}
	for j in 0 ..< NET_WORDS {
		if pres[j] != want[j] { return false }
		for b := want[j]; b != 0; b &= b - 1 {
			id := j * 64 + int(intrinsics.count_trailing_zeros(b))
			if !net_same_unit(s.cw.units[id], s.sw.units[id]) { return false }
		}
	}
	return true
}

// Culling and a budget through Netsync's API: 512 entities over a 1000 x 1000 field, a client whose
// view (exact, radius 120) walks across it, in a group of 3 far entities, with one always
// relevant, at 6000 bytes a second (100 a tick) and 5% loss. No snapshot passes the cap; once the
// loss stops and the world rests, the client holds exactly the relevant entities, with the
// server's values.
net_case_view :: proc() -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 4, .Encrypted, 50, 0, true) { return "view: open refused", false }
	if !Netsync.server_interest(&s.server, 0, 3, 120, 4) { return "view: server_interest refused", false }
	pos := ([^][3]f32)(raw_data(s.sw.units.pos))[:len(s.sw.units.pos)]
	if !Netsync.set_positions_3d(&s.server, 0, pos) { return "view: positions refused", false }
	transport.conditioner_set_rates(&s.se.t, 0, 0)
	transport.conditioner_set_rates(&s.ce.t, 0, 0)
	joined, ok := net_sim_join(s, 512, 10, 20)
	if !ok { return "view: no connection", false }
	transport.conditioner_set_rates(&s.se.t, 50, 0)
	transport.conditioner_set_rates(&s.ce.t, 50, 0)
	conn := s.server.live[0]
	cap, budget_ok := Netsync.set_budget(&s.server, &s.se, conn, 6000)
	group := s.sw.live[:3]
	always := s.sw.live[3]
	ok = budget_ok && Netsync.join_group(&s.server, conn, 0, 1)
	for id in group { ok = ok && Netsync.group_add(&s.server, 0, 1, id) }
	ok = ok && Netsync.set_always(&s.server, 0, always, true)
	if !ok { return "view: the view API refused", false }
	over, most := 0, 0
	eye: [3]f32
	for t in 0 ..< 400 {
		eye = {100 + f32(t) * 2, 0, 500}
		if !Netsync.set_view(&s.server, conn, 0, eye, true) { s.bad += 1 }
		before := s.server.snap.stats.bytes_out
		net_sim_tick(s, 512, 10)
		sent := s.server.snap.stats.bytes_out - before
		most = max(most, sent)
		if sent + endpoint.packet_overhead(&s.se) > cap { over += 1 }
	}
	transport.conditioner_set_rates(&s.se.t, 0, 0)
	transport.conditioner_set_rates(&s.ce.t, 0, 0)
	for _ in 0 ..< 120 { net_sim_tick(s, 512, 0) }
	for _ in 0 ..< 8 {
		s.now += NET_TICK_NS
		net_sim_pump(s)
	}
	exact := net_view_match(s, eye, 120, group, always)
	c := s.client.snap.stats
	ok = s.bad == 0 && over == 0 && exact && c.malformed == 0 && net_present_count(&s.client.snap) < 512 / 4
	name := fmt.tprintf("view (connected after %d ticks, cap %d bytes a tick, largest snapshot %d, over the cap %d, %d entities held)", joined, cap, most, over, net_present_count(&s.client.snap))
	return net_case_line(name, s, ok)
}

// Marks go with their entity, not with its id: a client with no view holds one owned entity, one of
// its group and one always relevant; they despawn, the world churns until all three ids have been
// taken again, and the client then holds nothing. A mark on an id that is not spawned is refused.
// Then three refusals that the log must name once: a connection past server_init's max_conns, twice,
// and a malformed snapshot, twice.
net_case_marks :: proc() -> (string, bool) {
	CHURN :: 8
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 61, .Encrypted, 0, 0, false) { return "marks: open refused", false }
	if !Netsync.server_interest(&s.server, 0, 3, 1, 1) { return "marks: server_interest refused", false }
	if _, ok := net_sim_join(s, 64, 4, 200); !ok { return "marks: no connection", false }
	v, conn := &s.server, s.server.live[0]
	marked := [3]u32{s.sw.live[0], s.sw.live[1], s.sw.live[2]}
	ok := Netsync.set_owned(v, conn, 0, marked[0])
	ok = Netsync.join_group(v, conn, 0, 0) && Netsync.group_add(v, 0, 0, marked[1]) && ok
	ok = Netsync.set_always(v, 0, marked[2], true) && ok
	for _ in 0 ..< 10 { net_sim_tick(s, 64, 4) }
	held := net_present_count(&s.client.snap)
	for id in marked { ok = ok && codec.id_has(codec.client_present(&s.client.snap, 0), id) }
	// The oldest go first, so the marked three go in the first round; net_world_step fills up again.
	back: bit_set[0 ..< 3]
	ticks := 0
	for ; ticks < 4 * NET_MAX_ENTITIES / CHURN && back != {0, 1, 2}; ticks += 1 {
		for id in s.sw.live[:CHURN] { ok = codec.server_despawn(&v.snap, 0, id) && ok }
		remove_range(&s.sw.live, 0, CHURN)
		if ticks == 0 { ok = !Netsync.set_always(v, 0, marked[2], true) && ok }
		net_sim_tick(s, 64, 4)
		for id, i in marked { if codec.server_live(&v.snap, 0, id) { back += {i} } }
	}
	for _ in 0 ..< 10 { net_sim_tick(s, 64, 4) }
	after := net_present_count(&s.client.snap)
	over := endpoint.Event{kind = .Connected, conn = {index = u32(len(v.peers))}}
	bad := endpoint.Event{kind = .Message, conn = s.client.conn, channel = Netsync.CHANNEL_DELTA, data = {1}}
	for _ in 0 ..< 2 {
		ok = !Netsync.server_event(v, over) && ok
		_, applied := Netsync.client_event(&s.client, bad)
		ok = ok && !applied
	}
	ok = ok && s.bad == 0 && held == 3 && back == {0, 1, 2} && after == 0 && s.client.snap.stats.malformed == 2
	line := fmt.tprintf("marks %s (%d marked entities held; all ids taken again after %d ticks, then %d held)", "ok" if ok else "FAIL", held, ticks, after)
	return line, ok
}

// Fails allocation number at (from 1), and counts what is live.
@(private = "file")
Net_Oom :: struct { back: mem.Allocator, n, at, live: int }

@(private = "file")
net_oom_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	o := (^Net_Oom)(data)
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		if size == 0 { break }
		o.n += 1
		if o.n == o.at { return nil, .Out_Of_Memory }
		o.live += 1
	case .Free: o.live -= int(old != nil)
	}
	return o.back.procedure(o.back.data, mode, size, alignment, old, old_size, loc)
}

// server_interest without the memory for its update workers, or for the last one's scratch: it
// fails as if never called, the client that is there still gets every entity, and a call with the
// memory works.
net_case_interest_oom :: proc() -> (string, bool) {
	CONNS :: 128 // two words of views, so two update workers
	cd, ok := net_codec(Netsync.engine_log)
	v := new(Netsync.Server)
	defer free(v)
	units := make(#soa[]Net_Unit, NET_MAX_ENTITIES)
	defer delete(units)
	o := Net_Oom{back = context.allocator}
	needs := 0
	for at_last in ([3]int{-1, 4, 0}) { // counts the allocations; fails the workers', then the last
		if !Netsync.server_init(v, &cd, {NET_MAX_ENTITIES}, {&units}, CONNS, {net_oom_proc, &o}, 60, 2) { return "interest oom: server_init refused", false }
		ok = Netsync.server_log_start(v, 1, 1 * mem.Megabyte, 1) && ok // for the live count at the end
		Netsync.server_event(v, {kind = .Connected, conn = {index = 1}})
		ok = ok && v.is_live[1]
		live := o.live
		o.n, o.at = 0, needs - at_last if at_last >= 0 else 0
		done := Netsync.server_interest(v, 0, 3, 1)
		if at_last < 0 {
			needs = o.n
			ok = ok && done && len(v.iworkers[0]) == 2
		} else {
			ok = ok && !done && o.live == live && v.interest[0].max_n == 0 && v.max_held[0] == 0 && v.iworkers[0] == nil && v.peers[1].kinds[0].relevant == nil
			ok = Netsync.server_interest(v, 0, 3, 1) && ok
			ok = ok && v.peers[1].kinds[0].relevant != nil && len(v.iworkers[0]) == 2
		}
		Netsync.server_destroy(v)
	}
	ok = ok && o.live == 0
	return fmt.tprintf("interest out of memory %s (%d allocations, %d live at the end)", "ok" if ok else "FAIL", needs, o.live), ok
}

// One fuzz seed: a packet for `tick`, the tick of the full snapshot the client applies before it
// (0 for none), and then the pool indices of its peer's packets since that base, which the client
// applies in order before it. prev is the tick its peer's client applied just before the base (0
// for none), which the delta may extrapolate from: the client applies that full first.
Net_Fuzz_Packet :: struct {
	prev: u32,
	base: u32,
	tick: u32,
	data: []u8,
	pre:  []int,
}

// Whether every present entity in `w` holds values its types allow.
net_world_sound :: proc(c: ^codec.Client, w: ^Net_World) -> bool {
	for word, j in codec.client_present(c, 0) {
		for b := word; b != 0; b &= b - 1 {
			id := j * 64 + int(intrinsics.count_trailing_zeros(b))
			if id >= len(w.units) { return false }
			u := w.units[id]
			if u8(u.kind) > u8(max(Net_Kind)) || transmute(u8)u.alive > 1 || u.hp < 0 || u.hp > 1000 { return false }
		}
	}
	return true
}

// The client's presence and entities, to tell a refused packet changed nothing.
Net_Client_State :: struct {
	present: [dynamic]u64,
	units:   [dynamic]Net_Unit,
}

net_state_save :: proc(st: ^Net_Client_State, c: ^codec.Client, w: ^Net_World) {
	pres := codec.client_present(c, 0)
	resize(&st.present, len(pres))
	copy(st.present[:], pres)
	resize(&st.units, len(w.units))
	for i in 0 ..< len(w.units) { st.units[i] = w.units[i] }
}

net_state_same :: proc(st: ^Net_Client_State, c: ^codec.Client, w: ^Net_World) -> bool {
	pres := codec.client_present(c, 0)
	if !slice.equal(pres, st.present[:]) || len(w.units) != len(st.units) { return false }
	for i in 0 ..< len(w.units) {
		if !net_same_unit(w.units[i], st.units[i]) { return false }
	}
	return true
}

// Rewrites `buf`, a copy of a valid packet, in one of eight ways; 0 leaves it valid.
net_mutate :: proc(r: ^Net_Lcg, buf: ^[dynamic]u8) -> (how: int) {
	how = net_below(r, 8)
	switch how {
	case 1:
		for _ in 0 ..= net_below(r, 4) { buf[net_below(r, len(buf))] ~= u8(1 + net_below(r, 255)) }
	case 2:
		resize(buf, net_below(r, len(buf)))
	case 3:
		for _ in 0 ..= net_below(r, 16) { append(buf, u8(net_next(r))) }
	case 4:
		// The leading 32-bit tick set to an edge value.
		if len(buf) < 4 {
			buf[0] ~= 1
			return
		}
		old: u32
		for i in 0 ..< 4 { old |= u32(buf[i]) << uint(8 * i) }
		values := [?]u32{0, 1, max(u32), old + 1, old - 1, net_next(r)}
		v := values[net_below(r, len(values))]
		for i in 0 ..< 4 { buf[i] = u8(v >> uint(8 * i)) }
	case 5:
		// A random tail, after the tick or from the first byte.
		keep := 4 if net_below(r, 2) == 0 else 0
		resize(buf, keep + net_below(r, 64))
		for i in keep ..< len(buf) { buf[i] = u8(net_next(r)) }
	case 6:
		// One bit of the first 40 bytes: the tick, the baseline offset, the kind's id lists.
		buf[net_below(r, min(len(buf), 40))] ~= u8(1) << uint(net_below(r, 8))
	case 7:
		i, j := net_below(r, len(buf)), net_below(r, len(buf))
		if buf[i] == buf[j] {
			buf[i] ~= 0x80
		} else {
			buf[i], buf[j] = buf[j], buf[i]
		}
	}
	return
}

NET_FUZZ_CASES :: 100_000
NET_FUZZ_ENTITIES :: 32 // ids released are taken again only SNAP_RING ticks later: 21 spawns over 30 ticks

// Mutated packets against a client of the generated codec on a small world: a refused packet must
// leave the client as it was, an applied one must leave entities whose values their types allow,
// an unmutated full must apply to the server's entities of its tick, and an unmutated delta must
// leave each entity as the server had it at some tick from the delta's base to its own (an id
// with an op in flight lags; no entity mixes two ticks' fields). The client starts empty every
// case. wire's snap_fuzz runs the same against a codec of two kinds.
net_case_fuzz :: proc() -> (string, bool) {
	cd, cok := net_codec(Netsync.engine_log)
	if !cok { return "fuzz: codec refused", false }
	sw, cw: Net_World
	net_world_init(&sw, NET_FUZZ_ENTITIES)
	net_world_init(&cw, NET_FUZZ_ENTITIES)
	defer net_world_destroy(&sw)
	defer net_world_destroy(&cw)
	server: codec.Server
	defer codec.server_destroy(&server)
	if !codec.server_init(&server, &cd, sw.max_n[:], sw.ptrs[:], context.allocator, Netsync.engine_log) {
		return "fuzz: server refused", false
	}
	hist: Net_History
	defer net_history_destroy(&hist)
	pool: [dynamic]Net_Fuzz_Packet
	fulls: [32][]u8
	defer {
		for p in pool {
			delete(p.data)
			delete(p.pre)
		}
		delete(pool)
		for f in fulls { delete(f) }
	}
	world := Net_Lcg{5}
	sizes := [?]int{8, 12, 5, 0, 9}
	// Delta peers ack every 1, 2, ... 6 ticks, so their deltas are against bases 1 to 6 back. A
	// delta leaves out what an earlier packet still in flight sent and nothing changed since, so a
	// client holding the full of a delta's base and that peer's packets after it, in order, holds
	// what that peer's client held.
	deltas: [6]codec.Peer
	sent: [6]u32 // each delta peer's last packet
	chain: [6][dynamic]int // each delta peer's pooled packets since its last ack
	defer for c in chain { delete(c) }
	for &dp in deltas { if !codec.peer_init(&server, &dp) { return "fuzz: peer refused", false } }
	defer for &dp in deltas { codec.peer_destroy(&server, &dp) }
	for t in 1 ..= 30 {
		if !net_world_step(&server, &sw, &world, sizes[(t - 1) / 6], 30) || !codec.server_capture(&server) {
			return "fuzz: server step refused", false
		}
		tick := server.tick
		net_history_record(&hist, tick, &sw)
		peer: codec.Peer
		if !codec.peer_init(&server, &peer) { return "fuzz: peer refused", false }
		pkt, _ := codec.server_encode(&server, &peer)
		fulls[tick] = slice.clone(pkt)
		codec.peer_destroy(&server, &peer)
		append(&pool, Net_Fuzz_Packet{tick = tick, data = slice.clone(pkt)})
		for &dp, i in deltas {
			prev, base := dp.prev, dp.acked
			delta, full := codec.server_encode(&server, &dp)
			if delta != nil { sent[i] = tick }
			if delta != nil && full { clear(&chain[i]) }
			if delta != nil && !full {
				append(&pool, Net_Fuzz_Packet{prev = prev, base = base, tick = tick, data = slice.clone(delta), pre = slice.clone(chain[i][:])})
				append(&chain[i], len(pool) - 1)
			}
			if t % (i + 1) == 0 {
				if !codec.server_ack(&server, &dp, {sent[i], ~u32(0)}) { return "fuzz: ack refused", false }
				clear(&chain[i])
			}
		}
	}
	buf: [dynamic]u8
	was: Net_Client_State
	defer {
		delete(buf)
		delete(was.present)
		delete(was.units)
	}
	rng := Net_Lcg{55}
	refused, applied, valid, bad: int
	start := time.tick_now()
	for _ in 0 ..< NET_FUZZ_CASES {
		for i in 0 ..< len(cw.units) { cw.units[i] = {} }
		client: codec.Client
		if !codec.client_init(&client, &cd, cw.max_n[:], cw.ptrs[:], context.allocator, Netsync.engine_log) {
			return "fuzz: client refused", false
		}
		defer codec.client_destroy(&client)
		p := pool[net_below(&rng, len(pool))]
		if p.prev != 0 && codec.client_apply(&client, fulls[p.prev]) != .None { bad += 1 }
		if p.base != 0 && codec.client_apply(&client, fulls[p.base]) != .None { bad += 1 }
		for j in p.pre { if codec.client_apply(&client, pool[j].data) != .None { bad += 1 } }
		net_state_save(&was, &client, &cw)
		resize(&buf, len(p.data))
		copy(buf[:], p.data)
		how := net_mutate(&rng, &buf)
		newest := client.newest
		if codec.client_apply(&client, buf[:]) != .None {
			refused += 1
			if client.newest != newest || !net_state_same(&was, &client, &cw) || how == 0 { bad += 1 }
			continue
		}
		applied += 1
		if !net_world_sound(&client, &cw) { bad += 1 }
		if how == 0 {
			valid += 1
			if !net_history_held(&hist, p.base if p.base != 0 else p.tick, p.tick, &client, &cw) { bad += 1 }
		}
		if codec.client_apply(&client, buf[:]) != .Stale { bad += 1 }
	}
	ms := time.duration_milliseconds(time.tick_since(start))
	ok := bad == 0 && valid > 0 && refused > 0
	line := fmt.tprintf(
		"fuzz %s (%d cases over %d packets in %.0f ms: applied %d, unmutated %d, refused %d, wrong %d)",
		"ok" if ok else "FAIL",
		NET_FUZZ_CASES,
		len(pool),
		ms,
		applied,
		valid,
		refused,
		bad,
	)
	return line, ok
}

NET_UDP_TICKS :: 120

// A server and a client Endpoint on 127.0.0.1 UDP: NET_UDP_TICKS ticks of 256 entities, 10%
// moving, each sent, applied and acked over real sockets, received through io_uring (.Uring). Reports wire bytes per tick, the
// client's receive time per tick, and the share of it in Netsync.client_event (check, apply,
// ack) against the rest of the endpoint's poll (syscalls, decryption, channels).
net_case_udp :: proc(security: endpoint.Security) -> (string, bool) {
	name := "udp encrypted" if security == .Encrypted else "udp plaintext"
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 6, security, 0, 0, false, backend = .Uring) { return fmt.tprintf("%s: open refused", name), false }
	s.now = time.tick_now()._nsec
	if !net_sim_connect(s) { return fmt.tprintf("%s: connect refused", name), false }
	for _ in 0 ..< 500 {
		s.now = time.tick_now()._nsec
		net_sim_pump(s)
		if s.client.connected && s.server.is_live[0] { break }
		time.sleep(time.Millisecond)
	}
	if !s.client.connected { return fmt.tprintf("%s: no connection in 500 ms", name), false }
	bytes0 := s.se.t.stats.tx_bytes + s.ce.t.stats.tx_bytes
	s.apply = 0
	poll: time.Duration
	for _ in 0 ..< NET_UDP_TICKS {
		s.now = time.tick_now()._nsec
		if !net_world_step(&s.server.snap, &s.sw, &s.world, 256, 10) || !Netsync.server_tick(&s.server, &s.se, s.now) { s.bad += 1 }
		net_history_record(&s.hist, s.server.snap.tick, &s.sw)
		endpoint.flush(&s.se, s.now)
		for spin := 0; spin < 100_000 && s.client.snap.newest != s.server.snap.tick; spin += 1 {
			start := time.tick_now()
			s.now = start._nsec
			endpoint.poll(&s.ce, s.now)
			poll += time.tick_since(start)
		}
		Netsync.client_send_input(&s.client, &s.ce, nil, s.client.snap.newest, s.now)
		endpoint.flush(&s.ce, s.now)
		endpoint.poll(&s.se, s.now)
	}
	c, v := s.client.snap.stats, s.server.snap.stats
	bytes := s.se.t.stats.tx_bytes + s.ce.t.stats.tx_bytes - bytes0
	share := 100 * f64(s.apply) / max(f64(poll), 1)
	ok :=
		s.bad == 0 &&
		s.client.snap.newest == s.server.snap.tick &&
		s.matched >= NET_UDP_TICKS &&
		s.lagged == 0 &&
		c.malformed == 0 &&
		v.bad_acks == 0 &&
		v.acks > 0 &&
		s.server.dropped == 0
	line := fmt.tprintf(
		"%s %s (ticks %d, fulls %d, deltas %d, applied %d, matched %d, acks %d, %d wire bytes per tick; client receive %.1f us per tick, %.0f%% of it in Netsync)",
		name,
		"ok" if ok else "FAIL",
		NET_UDP_TICKS,
		v.fulls,
		v.deltas,
		c.applied,
		s.matched,
		v.acks,
		bytes / NET_UDP_TICKS,
		time.duration_microseconds(poll) / NET_UDP_TICKS,
		share,
	)
	return line, ok
}

net_case_udp_encrypted :: proc() -> (string, bool) { return net_case_udp(.Encrypted) }
net_case_udp_plaintext :: proc() -> (string, bool) { return net_case_udp(.Plaintext) }

NET_MSGS :: 600

// The i-th message the messages case sends: purchases, and every third a chat line.
net_msg_want :: proc(i: int) -> Net_Msg {
	if i % 3 == 2 { return Net_Say{text = fmt.tprintf("line %d: gg 𝄞 €", i)} }
	return Net_Buy{item = u16(i % 1000), count = u8(1 + i % 99)}
}

net_msgs_in_order :: proc(list: []Net_Msg) -> bool {
	for m, i in list {
		switch w in net_msg_want(i) {
		case Net_Buy:
			if v, is_buy := m.(Net_Buy); !is_buy || v != w { return false }
		case Net_Say:
			if v, is_say := m.(Net_Say); !is_say || v.text != w.text { return false }
		}
	}
	return true
}

// At 20% loss, 5% duplication and reordering, the client sends NET_MSGS messages, a few a tick
// and once 60 in one tick (several batches), and the server echoes each: both sides get every
// one, once and in order, the snapshots converge and every ack the server takes is sound. Then a
// batch no codec makes (empty) is refused and counted on the connection, and nothing reaches the
// inbox. On the Ring with up to 3 ticks of jitter, and over io_uring sockets with 300 ms of it.
net_case_messages :: proc() -> (string, bool) { return net_case_messages_on("messages", .Ring, -1) }
net_case_messages_uring :: proc() -> (string, bool) { return net_case_messages_on("messages uring 300 ms jitter", .Uring, 300_000_000) }

net_case_messages_on :: proc(name: string, backend: transport.Backend, jitter_ns: i64) -> (string, bool) {
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 7, .Encrypted, 200, 50, true, backend, jitter_ns) { return fmt.tprintf("%s: open refused", name), false }
	if _, ok := net_sim_join(s, 64, 4, 200); !ok { return fmt.tprintf("%s: no connection", name), false }
	sent := 0
	for t := 0; sent < NET_MSGS; t += 1 {
		for _ in 0 ..< (60 if t == 40 else 1 + t % 5) {
			if sent == NET_MSGS { break }
			m := net_msg_want(sent)
			if !Netsync.client_msg(&s.client, &s.ce, &m, s.now) { s.bad += 1 }
			sent += 1
		}
		net_sim_tick(s, 64, 4)
	}
	converged := net_sim_converged(s, 1, 64, 4)
	for _ in 0 ..< 20 { net_sim_tick(s, 64, 4) }
	heard_s, heard_c := len(s.heard_s), len(s.heard_c)
	mc := &s.server.msgs[s.server.live[0].index]
	// The link still reorders, so the batch takes a few ticks.
	bogus := endpoint.send(&s.ce, s.client.conn, Netsync.CHANNEL_MSG, []u8{0}, s.now)
	for t := 0; t < 60 && mc.refused == 0; t += 1 { net_sim_tick(s, 64, 4) }
	v := s.server.snap.stats
	ok :=
		converged &&
		s.se.t.stats.cond_dropped > 0 &&
		s.se.t.stats.cond_duped > 0 &&
		v.acks > 0 &&
		v.bad_acks == 0 &&
		bogus == .Ok &&
		s.bad == 0 &&
		heard_s == NET_MSGS &&
		heard_c == NET_MSGS &&
		len(s.heard_s) == NET_MSGS &&
		net_msgs_in_order(s.heard_s[:]) &&
		net_msgs_in_order(s.heard_c[:]) &&
		mc.refused == 1 &&
		mc.stats.faults[.Length] == 1 &&
		mc.stats.messages == NET_MSGS &&
		mc.blocked == 0 &&
		s.client.msgs.blocked == 0 &&
		s.client.msgs.refused == 0 &&
		s.client.msgs.stats.messages == NET_MSGS
	line := fmt.tprintf(
		"%s %s (sent %d, server got %d in %d batches, client got %d in %d batches, refused %d; snapshots converged %v, acks %d, bad acks %d; conditioner dropped %d, duplicated %d)",
		name,
		"ok" if ok else "FAIL",
		sent,
		heard_s,
		mc.stats.batches,
		heard_c,
		s.client.msgs.stats.batches,
		mc.refused,
		converged,
		v.acks,
		v.bad_acks,
		s.se.t.stats.cond_dropped + s.ce.t.stats.cond_dropped,
		s.se.t.stats.cond_duped + s.ce.t.stats.cond_duped,
	)
	return line, ok
}

// 3 seconds in which nothing arrives either way, the client queuing 8 messages a tick all along and
// queuing one again until it is taken: its reliable window fills, sends are refused, and once the
// link is back every message that was taken arrives, once and in order, and so does its echo. The
// first refusal is one warning.
net_case_messages_silent :: proc() -> (string, bool) {
	name := "messages over 3 s of silence"
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 9, .Encrypted, 0, 0, false) { return fmt.tprintf("%s: open refused", name), false }
	if _, ok := net_sim_join(s, 64, 4, 200); !ok { return fmt.tprintf("%s: no connection", name), false }
	sent, waited := 0, 0
	for t in 0 ..< 240 {
		if t == 30 || t == 210 {
			loss := 1000 if t == 30 else 0
			transport.conditioner_set_rates(&s.se.t, loss, 0)
			transport.conditioner_set_rates(&s.ce.t, loss, 0)
		}
		for _ in 0 ..< 8 {
			m := net_msg_want(sent)
			if !Netsync.client_msg(&s.client, &s.ce, &m, s.now) {
				waited += 1
				break
			}
			sent += 1
		}
		net_sim_tick(s, 64, 4)
	}
	for t := 0; t < 600 && len(s.heard_c) < sent; t += 1 { net_sim_tick(s, 64, 4) }
	mc := &s.server.msgs[s.server.live[0].index]
	ok :=
		net_sim_converged(s, 1, 64, 4) &&
		s.client.connected &&
		s.bad == 0 &&
		waited > 0 &&
		s.client.msgs.blocked > 0 &&
		mc.blocked == 0 &&
		len(s.heard_s) == sent &&
		len(s.heard_c) == sent &&
		net_msgs_in_order(s.heard_s[:]) &&
		net_msgs_in_order(s.heard_c[:]) &&
		mc.refused == 0 &&
		s.client.msgs.refused == 0
	line := fmt.tprintf(
		"%s %s (sent %d, server got %d, client got %d; %d sends refused, %d ticks waited; server's refused %d)",
		name,
		"ok" if ok else "FAIL",
		sent,
		len(s.heard_s),
		len(s.heard_c),
		s.client.msgs.blocked,
		waited,
		mc.blocked,
	)
	return line, ok
}

// Message edges end to end over io_uring sockets: 256 tiny messages in one tick go as one full
// batch; a message at its type's max length arrives intact; the server echoes each, in order.
// Batches no codec makes, one empty and one at endpoint.MAX_MESSAGE bytes, are refused and
// counted with nothing reaching the inbox, one byte more is refused by the endpoint, and the
// connection still carries a message after.
net_case_message_edges :: proc() -> (string, bool) {
	name :: "message edges uring"
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 8, .Encrypted, 0, 0, false, .Uring) { return fmt.tprintf("%s: open refused", name), false }
	if _, ok := net_sim_join(s, 64, 4, 200); !ok { return fmt.tprintf("%s: no connection", name), false }
	mc := &s.server.msgs[s.server.live[0].index]
	b0 := mc.stats.batches
	want: [dynamic]Net_Msg
	defer delete(want)
	for i in 0 ..< codec.MSG_BATCH_MAX {
		m: Net_Msg = Net_Buy{item = u16(i * 7 % 1000), count = u8(1 + i % 99)}
		append(&want, m)
		if !Netsync.client_msg(&s.client, &s.ce, &m, s.now) { s.bad += 1 }
	}
	net_sim_tick(s, 64, 4)
	one_batch := mc.stats.batches - b0 == 1
	// 40 three-byte runes: the 120 bytes Net_Say's max= allows.
	long := strings.repeat("€", 40, context.temp_allocator)
	say: Net_Msg = Net_Say{text = long}
	append(&want, say)
	if !Netsync.client_msg(&s.client, &s.ce, &say, s.now) { s.bad += 1 }
	for _ in 0 ..< 4 { net_sim_tick(s, 64, 4) }
	heard_s, heard_c := len(s.heard_s), len(s.heard_c)
	big := make([]u8, endpoint.MAX_MESSAGE + 1)
	defer delete(big)
	empty := endpoint.send(&s.ce, s.client.conn, Netsync.CHANNEL_MSG, big[:1], s.now)
	full := endpoint.send(&s.ce, s.client.conn, Netsync.CHANNEL_MSG, big[:endpoint.MAX_MESSAGE], s.now)
	over := endpoint.send(&s.ce, s.client.conn, Netsync.CHANNEL_MSG, big, s.now)
	for t := 0; t < 60 && mc.refused < 2; t += 1 { net_sim_tick(s, 64, 4) }
	after: Net_Msg = Net_Buy{item = 999, count = 99}
	append(&want, after)
	if !Netsync.client_msg(&s.client, &s.ce, &after, s.now) { s.bad += 1 }
	for _ in 0 ..< 4 { net_sim_tick(s, 64, 4) }
	same :: proc(got, want: []Net_Msg) -> bool {
		if len(got) != len(want) { return false }
		for m, i in got {
			switch w in want[i] {
			case Net_Buy:
				if v, is_buy := m.(Net_Buy); !is_buy || v != w { return false }
			case Net_Say:
				if v, is_say := m.(Net_Say); !is_say || v.text != w.text { return false }
			}
		}
		return true
	}
	ok :=
		s.bad == 0 &&
		one_batch &&
		heard_s == len(want) - 1 &&
		heard_c == len(want) - 1 &&
		empty == .Ok &&
		full == .Ok &&
		over == .Too_Big &&
		mc.refused == 2 &&
		mc.stats.faults[.Length] == 2 &&
		mc.blocked == 0 &&
		same(s.heard_s[:], want[:]) &&
		same(s.heard_c[:], want[:]) &&
		s.client.msgs.refused == 0 &&
		s.client.connected &&
		s.server.is_live[0]
	line := fmt.tprintf(
		"%s %s (%d tiny in one batch %v, %d-byte say, server got %d, client got %d, refused %d, %v past MAX_MESSAGE)",
		name,
		"ok" if ok else "FAIL",
		codec.MSG_BATCH_MAX,
		one_batch,
		len(long),
		len(s.heard_s),
		len(s.heard_c),
		mc.refused,
		over,
	)
	return line, ok
}

// Who the server drops for its acks: a client 10 s of ticks behind, and no other. A spectator that
// joins a server long up stays, also over 8 s without acks around 15 s in which the server stands
// still. One that never acks, one that acks a tick further every 9 s, and one whose downlink died
// go once they are 600 ticks behind, and the server's game gets one Disconnected for each.
net_case_silent_acks :: proc() -> (string, bool) {
	name :: "silent acks"
	LIMIT :: 10 * 60
	all := true
	out := strings.builder_make(context.temp_allocator)
	strings.write_string(&out, name)
	for how, h in ([4]string{"spectator", "never", "creeping", "dead downlink"}) {
		s := new(Net_Sim)
		defer free(s)
		defer net_sim_close(s)
		if !net_sim_open(s, u64(20 + h), .Encrypted, 0, 0, false) { return name + ": open refused", false }
		if h == 0 { for _ in 0 ..< LIMIT + 100 { net_sim_tick(s, 64, 4) } }
		if h == 1 { s.acks = .None }
		if _, ok := net_sim_join(s, 64, 4, 200); !ok { return name + ": no connection", false }
		since := s.joined // the last tick the server knows the client got
		ok := true
		switch h {
		case 0:
			for _ in 0 ..< LIMIT + 100 { net_sim_tick(s, 64, 4) }
			s.acks = .None
			for _ in 0 ..< LIMIT / 2 { net_sim_tick(s, 64, 4) }
			for _ in 0 ..< 15 * 60 {
				s.now += NET_TICK_NS
				net_sim_pump(s)
			}
			for _ in 0 ..< LIMIT / 2 - 20 { net_sim_tick(s, 64, 4) }
			s.acks = .Each
			for _ in 0 ..< LIMIT + 100 { net_sim_tick(s, 64, 4) }
			ok = s.gone == 0 && s.server.cut == 0 && s.server.is_live[0] && s.client.connected && net_sim_converged(s, 1, 64, 4)
		case 1:
		case 2:
			for _ in 0 ..< 60 { net_sim_tick(s, 64, 4) }
			s.acks = .Creep
			s.claimed, s.crept = s.server.peers[0].acked, s.server.snap.tick
			since = s.claimed + 1 // it creeps once before the limit
		case 3:
			for _ in 0 ..< 60 { net_sim_tick(s, 64, 4) }
			transport.conditioner_set_rates(&s.se.t, 1000, 0)
			since = s.server.peers[0].acked
		}
		if h != 0 {
			for t := 0; t < 3 * LIMIT && s.gone == 0; t += 1 { net_sim_tick(s, 64, 4) }
			behind := int(s.left) - int(since)
			ok = s.gone == 1 && s.server.cut == 1 && !s.server.is_live[0] && endpoint.conn_count(&s.se) == 0
			ok = ok && behind > LIMIT && behind <= LIMIT + (4 if h == 3 else 1) // acks on their way when it died
			for _ in 0 ..< 60 { net_sim_tick(s, 64, 4) }
			ok = ok && s.gone == 1 && s.server.cut == 1 && !s.client.connected
			fmt.sbprintf(&out, "%s %s %s after %d ticks", "," if h > 1 else ";", how, "gone" if ok else "FAIL", behind)
		} else {
			fmt.sbprintf(&out, " %s %s", how, "stays" if ok else "FAIL")
		}
		ok = ok && s.bad == 0
		all = all && ok
	}
	fmt.sbprintf(&out, " (%s)", "ok" if all else "FAIL")
	return strings.to_string(out), all
}

// The game of net_case_cut_events: at the first Disconnected it despawns entities, ends the other
// two clients and takes in two that wait, all inside the server_tick that dropped the first.
Net_Cut_Game :: struct {
	s:       ^Net_Sim,
	clients: [4]endpoint.Endpoint, // the second and third client, then the two that wait
	live:    [4]endpoint.Conn_Handle, // the server's connections by index
	joined:  int,
	gone:    int,
	held:    int, // despawned ids still held right after the game's despawns
}

net_cut_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	g := (^Net_Cut_Game)(user)
	s := g.s
	Netsync.server_event(&s.server, ev)
	#partial switch ev.kind {
	case .Connected:
		g.joined += 1
		g.live[ev.conn.index] = ev.conn
	case .Disconnected, .Timed_Out:
		g.gone += 1
		if g.gone != 1 { return }
		if !net_world_step(&s.server.snap, &s.sw, &s.world, 40, 0) { s.bad += 1 }
		g.held = codec.held_despawned(&s.server.snap, 0)
		for other in g.live[:3] {
			if other == ev.conn { continue }
			endpoint.disconnect(e, other, s.now)
			Netsync.server_event(&s.server, {kind = .Disconnected, conn = other})
		}
		for &c in g.clients[2:] {
			if !endpoint.connect(&c, transport.addr4(127, 0, 0, 1, transport.local(&e.t).port), nil, s.now) { s.bad += 1 }
			for _ in 0 ..< 8 {
				endpoint.poll(&c, s.now)
				endpoint.poll(e, s.now)
			}
		}
	}
}

// Three clients fall behind on the same tick, and the game's handler for the first changes who is
// connected and what lives: the two the game ended are not dropped again, the two that took
// connection indices of the three stay, and every despawned id comes back.
net_case_cut_events :: proc() -> (string, bool) {
	name :: "cut events"
	s := new(Net_Sim)
	defer free(s)
	defer net_sim_close(s)
	if !net_sim_open(s, 30, .Encrypted, 0, 0, false, backend = .Udp) { return name + ": open refused", false }
	g := new(Net_Cut_Game)
	defer free(g)
	g.s = s
	s.se.cfg.on_event, s.se.cfg.user = net_cut_events, g
	s.ce.cfg.on_event = nil // no client acks
	s.acks = .None
	opened := 0
	defer for &c in g.clients[:opened] { endpoint.close(&c, s.now) }
	for &c in g.clients {
		if !endpoint.open(&c, s.ce.cfg, context.allocator) { return name + ": open refused", false }
		opened += 1
	}
	to := transport.addr4(127, 0, 0, 1, transport.local(&s.se.t).port)
	for &c in g.clients[:2] {
		if !endpoint.connect(&c, to, nil, s.now) { return name + ": connect refused", false }
	}
	if !net_sim_connect(s) { return name + ": connect refused", false }
	for _ in 0 ..< 200 {
		if g.joined == 3 { break }
		s.now += NET_TICK_NS
		for &c in g.clients[:2] { endpoint.poll(&c, s.now) }
		net_sim_pump(s)
	}
	if g.joined != 3 { return name + ": no connection", false }
	ticks := 0
	for ; ticks < 2 * 600 && g.gone == 0; ticks += 1 {
		for &c in g.clients { endpoint.poll(&c, s.now) }
		net_sim_tick(s, 64, 4)
	}
	held := codec.held_despawned(&s.server.snap, 0)
	for _ in 0 ..< 60 {
		for &c in g.clients { endpoint.poll(&c, s.now) }
		net_sim_tick(s, 64, 4)
	}
	v := &s.server
	ok := s.bad == 0 && ticks == 601 && v.cut == 1 && g.gone == 1 && g.joined == 5 && g.held == 24 && held == 0
	ok = ok && v.is_live[0] && v.is_live[1] && !v.is_live[2] && endpoint.conn_count(&s.se) == 2
	return fmt.tprintf(
		"%s %s (dropped after %d ticks: %d by the server, %d events, %d joined, %d live; despawned ids held %d, then %d)",
		name, "ok" if ok else "FAIL", ticks, v.cut, g.gone, g.joined, endpoint.conn_count(&s.se), g.held, held,
	), ok
}

// Who keeps despawned ids, in a game that spawns and despawns one every other tick and must never
// run out. An honest client stays, also over 9.5 s in which nothing gets through. One that acks in
// time, but claims lost every packet a despawn came in, is sent a full snapshot 10 to 11 s after
// the first of them, and again as often as it goes on: its ack of the full frees the ids, and it
// stays. One that acks no full either is dropped for its acks, so no id is held past 21 s.
net_case_pinned_ids :: proc() -> (string, bool) {
	name :: "pinned ids"
	LIMIT :: 10 * 60
	OUTAGE :: LIMIT - 30
	all := true
	out := strings.builder_make(context.temp_allocator)
	strings.write_string(&out, name)
	for how, h in ([4]string{"honest", "outage", "claiming losses", "claiming the full lost"}) {
		s := new(Net_Sim)
		defer free(s)
		defer net_sim_close(s)
		if !net_sim_open(s, u64(40 + h), .Encrypted, 0, 0, false) { return name + ": open refused", false }
		if _, ok := net_sim_join(s, 64, 4, 200); !ok { return name + ": no connection", false }
		for _ in 0 ..< 10 { net_sim_tick(s, 64, 4) }
		if h == 2 { s.acks = .Claim_Lost }
		if h == 3 { s.acks = .Claim_Full_Lost }
		s.claimed = s.client.snap.newest
		v := &s.server
		most, age := 0, 0
		for i in 0 ..< 5 * LIMIT {
			if h == 1 && (i == 100 || i == 100 + OUTAGE) {
				transport.conditioner_set_rates(&s.se.t, 1000 if i == 100 else 0, 0)
				transport.conditioner_set_rates(&s.ce.t, 1000 if i == 100 else 0, 0)
			}
			// Every 16th tick the 8 oldest go; the tick after, net_world_step spawns 8 in their place.
			n := 56 if v.snap.tick % 16 == 0 else 64
			if n == 56 {
				for id in s.sw.live[:8] { if !codec.server_despawn(&v.snap, 0, id) { s.bad += 1 } }
				remove_range(&s.sw.live, 0, 8)
			}
			net_sim_tick(s, n, 4)
			most = max(most, codec.held_despawned(&v.snap, 0))
			age = max(age, codec.held_despawned_age(&v.snap))
			if s.bad != 0 { break }
		}
		// Honest again, the liar still refuses the despawns it claimed lost, since it applied them:
		// the next full frees their ids too.
		if h == 2 {
			s.acks = .Each
			for _ in 0 ..< LIMIT + 70 { net_sim_tick(s, 64, 4) }
		}
		forced := v.snap.stats.held_late
		ok := s.bad == 0 && v.snap.stats.bad_acks == 0
		if h == 3 {
			ok = ok && s.gone == 1 && v.cut == 1 && forced == 1 && age > 2 * LIMIT && age <= 21 * 60
		} else {
			ok = ok && s.gone == 0 && v.cut == 0 && s.client.connected && net_sim_converged(s, 1, 64, 4)
			switch h {
			case 0: ok = ok && forced == 0 && age < 30
			case 1: ok = ok && forced == 0 && age >= OUTAGE - 16 && age <= LIMIT
			case 2: ok = ok && forced == 5 && age > LIMIT && age <= LIMIT + 70
			}
		}
		held := codec.held_despawned(&v.snap, 0)
		ok = ok && held == 0
		all = all && ok
		fmt.sbprintf(
			&out, "%s %s %s %s (%d fulls forced, at most %d ids held and %d ticks long, then %d)",
			"," if h > 0 else "", how, "dropped" if s.gone > 0 else "stays", "ok" if ok else "FAIL", forced, most, age, held,
		)
	}
	fmt.sbprintf(&out, " (%s)", "ok" if all else "FAIL")
	return strings.to_string(out), all
}

// Runs every netsync case: "PASS" and a line per case, or "FAIL" and the same lines.
bag_netsync_check :: proc(self: ^Bag) -> godot.String {
	cases := [?]proc() -> (string, bool) {
		net_case_lossless,
		net_case_resize,
		net_case_late_joiner,
		net_case_view,
		net_case_marks,
		net_case_interest_oom,
		net_case_fuzz,
		net_case_messages,
		net_case_messages_uring,
		net_case_messages_silent,
		net_case_message_edges,
		net_case_silent_acks,
		net_case_cut_events,
		net_case_pinned_ids,
		net_case_udp_encrypted,
		net_case_udp_plaintext,
		net_case_predict,
		net_case_restart,
		net_case_stall,
		net_case_limit,
		net_case_replay,
		net_case_watch,
		net_case_monitors,
		net_case_monitors_predict,
		net_case_record,
	}
	b := strings.builder_make(context.temp_allocator)
	all := true
	for run in cases {
		line, ok := run()
		all = all && ok
		strings.write_string(&b, "\n  ")
		strings.write_string(&b, line)
	}
	return godot.string_of(fmt.tprintf("%s%s", "PASS" if all else "FAIL", strings.to_string(b)))
}
