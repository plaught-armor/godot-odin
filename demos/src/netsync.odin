package demos

import "core:mem"
import "core:time"
import "../../godot"
import "../../godot/Netsync"
import wire "wire:."

// Snapshot sync, sides C and D of `project/netsync/netsync_check.gd`: a server column of positions
// sent through godot/Netsync and package wire to a client, as deltas against the client's last
// acked tick: C over UDP sockets on 127.0.0.1, D over wire's in-process Ring link, each encrypted
// and plaintext. The check runs the same moves through a MultiplayerSynchronizer per entity (A)
// and through GDScript packing deltas into a PackedByteArray over ENet (B), and compares bytes on
// the wire and sync time per tick.
NetsyncOdin :: struct {
	server_pos:    [dynamic]godot.Vector3 `godot:"-"`,
	client_pos:    [dynamic]godot.Vector3 `godot:"-"`,
	server_cols:   [1]Netsync.Pod_Column `godot:"-"`,
	client_cols:   [1]Netsync.Pod_Column `godot:"-"`,
	server_schema: Netsync.Schema `godot:"-"`,
	client_schema: Netsync.Schema `godot:"-"`,
	server:        Netsync.Server `godot:"-"`,
	client:        Netsync.Client `godot:"-"`,
	se:            wire.Endpoint `godot:"-"`,
	ce:            wire.Endpoint `godot:"-"`,
	link:          wire.Ring_Link `godot:"-"`,
	ring:          bool `godot:"-"`,
	opened:        bit_set[Netsync_Opened] `godot:"-"`,
	connected:     bool `godot:"-"`,
	rng:           u32 `godot:"-"`,
	sync:          time.Duration `godot:"-"`,
	bytes0:        int `godot:"-"`,
}

Netsync_Opened :: enum u8 {
	Schemas,
	Sides,
	Link,
	Server,
	Client,
}

NETSYNC_BUILD :: u64(0x64656d6f6e657431) // "demonet1"

register_netsync :: proc() {
	c := godot.class(NetsyncOdin, "NetsyncOdin", "RefCounted", netsync_notification)
	godot.method(c, "setup", netsync_setup, {"count", "seed", "ring", "encrypted"})
	godot.method(c, "clear", netsync_free)
	godot.method(c, "step", netsync_step, {"moving"})
	godot.method(c, "finish", netsync_finish)
	godot.method(c, "positions", netsync_positions)
	godot.method(c, "sync_usec", netsync_sync_usec)
	godot.method(c, "wire_bytes", netsync_wire_bytes)
}

netsync_notification :: proc(self: ^NetsyncOdin, what: i64) {
	if what == PREDELETE { netsync_free(self) }
}

netsync_free :: proc(self: ^NetsyncOdin) {
	now := time.tick_now()._nsec
	if .Client in self.opened { wire.endpoint_close(&self.ce, now) }
	if .Server in self.opened { wire.endpoint_close(&self.se, now) }
	if .Link in self.opened { wire.ring_link_destroy(&self.link, context.allocator) }
	if .Sides in self.opened {
		Netsync.server_destroy(&self.server)
		Netsync.client_destroy(&self.client)
	}
	if .Schemas in self.opened {
		Netsync.schema_destroy(&self.server_schema)
		Netsync.schema_destroy(&self.client_schema)
	}
	delete(self.server_pos)
	delete(self.client_pos)
	self^ = {}
}

netsync_server_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	Netsync.server_event(&(^NetsyncOdin)(user).server, ev)
}

netsync_client_events :: proc(user: rawptr, e: ^wire.Endpoint, ev: wire.Event) {
	self := (^NetsyncOdin)(user)
	if ev.kind == .Connected { self.connected = true }
	Netsync.client_event(&self.client, e, ev, time.tick_now()._nsec)
}

// Both endpoints poll and flush, the client first.
netsync_pump :: proc(self: ^NetsyncOdin) {
	now := time.tick_now()._nsec
	wire.endpoint_poll(&self.ce, now)
	wire.endpoint_flush(&self.ce, now)
	wire.endpoint_poll(&self.se, now)
	wire.endpoint_flush(&self.se, now)
}

// `count` entities on a 32-wide grid, and a connected server and client, over the Ring link or
// UDP on 127.0.0.1, encrypted or plaintext. False, with an engine error, when a side or the
// connection fails.
netsync_setup :: proc(self: ^NetsyncOdin, count: i64, seed: i64, ring: bool, encrypted: bool) -> bool {
	netsync_free(self)
	self.rng = u32(seed) | 1
	self.ring = ring
	resize(&self.server_pos, int(count))
	for &p, i in self.server_pos { p = {f32(i % 32), 0, f32(i / 32)} }
	self.server_cols = {Netsync.column("pos", &self.server_pos, godot.pod_vector3)}
	self.client_cols = {Netsync.column("pos", &self.client_pos, godot.pod_vector3)}
	self.opened += {.Schemas}
	if !Netsync.schema_init(&self.server_schema, self.server_cols[:]) ||
	   !Netsync.schema_init(&self.client_schema, self.client_cols[:]) {
		return false
	}
	self.opened += {.Sides}
	if !Netsync.server_init(&self.server, &self.server_schema, int(count), 1) ||
	   !Netsync.client_init(&self.client, &self.client_schema, int(count)) {
		return false
	}
	kp, ok := wire.keypair_generate()
	if !ok {
		godot.error("odin: NetsyncOdin.setup: no keypair")
		return false
	}
	cfg := wire.Endpoint_Config {
		security   = .Encrypted if encrypted else .Plaintext,
		build_hash = NETSYNC_BUILD,
		channels   = Netsync.CHANNELS[:],
		max_conns  = 1,
		user       = self,
	}
	cfg.transport.log = Netsync.engine_log
	if ring {
		if !wire.ring_link_init(&self.link, 1024, wire.MTU_DEFAULT, context.allocator) {
			godot.error("odin: NetsyncOdin.setup: no Ring link")
			return false
		}
		self.opened += {.Link}
		cfg.transport.backend, cfg.transport.link = .Ring, &self.link
	} else {
		cfg.transport.backend, cfg.transport.bind = .Udp, wire.addr4(127, 0, 0, 1, 0)
	}
	scfg, ccfg := cfg, cfg
	scfg.role, scfg.keypair, scfg.on_event = .Server, kp, netsync_server_events
	ccfg.role, ccfg.server_public, ccfg.on_event, ccfg.transport.side = .Client, kp.public, netsync_client_events, 1
	if !wire.endpoint_open(&self.se, scfg, context.allocator) { return false }
	self.opened += {.Server}
	if !wire.endpoint_open(&self.ce, ccfg, context.allocator) { return false }
	self.opened += {.Client}
	to := wire.Addr{} if ring else wire.addr4(127, 0, 0, 1, wire.transport_local(&self.se.t).port)
	if !wire.endpoint_connect(&self.ce, to, nil, time.tick_now()._nsec) { return false }
	for _ in 0 ..< 500 {
		netsync_pump(self)
		if self.connected && self.server.is_live[0] { break }
		time.sleep(time.Millisecond)
	}
	if !self.connected || !self.server.is_live[0] {
		godot.error("odin: NetsyncOdin.setup: no connection in 500 ms")
		return false
	}
	self.bytes0 = self.se.t.stats.tx_bytes + self.ce.t.stats.tx_bytes
	return true
}

// Moves about `moving` percent of the entities, as the check's GDScript does from the same seed,
// then syncs one tick: capture, encode, send, the client's receive, apply and ack, and the
// server's receive of the ack. Only the sync is timed.
netsync_step :: proc(self: ^NetsyncOdin, moving: i64) {
	if .Client not_in self.opened { return }
	for &p in self.server_pos {
		r := next_random(&self.rng)
		if i64(r % 100) >= moving { continue }
		p += {f32((r >> 8) % 7) - 3, 0, f32((r >> 16) % 7) - 3}
	}
	start := time.tick_now()
	defer self.sync += time.tick_since(start)
	now := start._nsec
	if !Netsync.server_tick(&self.server, &self.se, now) { return }
	wire.endpoint_flush(&self.se, now)
	// Loopback UDP is not instant: the client polls until the tick lands, at most 10k times.
	for spin := 0; spin < 10_000 && self.client.snap.newest != self.server.snap.tick; spin += 1 {
		wire.endpoint_poll(&self.ce, time.tick_now()._nsec)
	}
	now = time.tick_now()._nsec
	wire.endpoint_flush(&self.ce, now)
	wire.endpoint_poll(&self.se, now)
}

// Waits up to 500 ms for the client to reach the server's newest tick. Whether its positions then
// equal the server's, bit for bit.
netsync_finish :: proc(self: ^NetsyncOdin) -> bool {
	if .Client not_in self.opened { return false }
	for _ in 0 ..< 500 {
		if self.client.snap.newest == self.server.snap.tick { break }
		time.sleep(time.Millisecond)
		netsync_pump(self)
	}
	return self.client.snap.newest == self.server.snap.tick && len(self.client_pos) == len(self.server_pos) &&
		mem.compare(mem.slice_to_bytes(self.client_pos[:]), mem.slice_to_bytes(self.server_pos[:])) == 0
}

netsync_positions :: proc(self: ^NetsyncOdin) -> godot.PackedVector3Array { return godot.packed_of_vector3(self.client_pos[:]) }
netsync_sync_usec :: proc(self: ^NetsyncOdin) -> i64 { return i64(time.duration_microseconds(self.sync)) }
// Datagram bytes both endpoints sent since the connection, wire's headers, acks and tags
// included, IP and UDP headers not.
netsync_wire_bytes :: proc(self: ^NetsyncOdin) -> i64 {
	return i64(self.se.t.stats.tx_bytes + self.ce.t.stats.tx_bytes - self.bytes0)
}
