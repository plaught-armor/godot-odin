package demos

import "core:fmt"
import "core:mem"
import "core:time"
import "../../godot"
import "../../godot/Netsync"
import "wire:transport"
import "wire:crypto"
import "wire:endpoint"
import "wire:codec"

// Snapshot sync, sides C and D of `project/netsync/netsync_check.gd`: a server's entity positions
// sent through godot/Netsync and package wire's generated codec to a spectator client, as deltas
// against the client's last acked tick (the ack rides the client's input packet): C over UDP sockets on 127.0.0.1 received through io_uring (.Uring), D over wire's in-process Ring link, each encrypted
// and plaintext. The check runs the same moves through a MultiplayerSynchronizer per entity (A)
// and through GDScript packing deltas into a PackedByteArray over ENet (B), and compares bytes on
// the wire and sync time per tick.
// The synced entity: one position, quantized to 0.01 in +-4096. The demo's moves are whole
// units, which the codec carries exactly. demos/src/gen_codec.odin is its codec (tools/codecgen;
// demos/build.sh checks it is current).
Netsync_Ent :: struct {
	pos: godot.Vector3 `wire:"min=-4096,max=4096,q=0.01"`,
}

// One-off messages on Netsync.CHANNEL_MSG, for `messages`: the client buys and chats, and the
// server echoes each chat line back. gen_codec.odin is their codec too (--message).
Netsync_Purchase :: struct {
	item: u16 `wire:"min=0,max=4095"`,
	qty:  u8  `wire:"min=1,max=64"`,
}

Netsync_Chat_Channel :: enum u8 {
	All,
	Team,
	Whisper,
}

Netsync_Chat :: struct {
	text:    string `wire:"max=200"`,
	channel: Netsync_Chat_Channel,
}

NetsyncOdin :: struct {
	server_ents: #soa[]Netsync_Ent `godot:"-"`,
	client_ents: #soa[]Netsync_Ent `godot:"-"`,
	server_ptrs: [1]rawptr `godot:"-"`,
	client_ptrs: [1]rawptr `godot:"-"`,
	max_n:       [1]int `godot:"-"`,
	codec:       codec.Codec `godot:"-"`,
	server:      Netsync.Server `godot:"-"`,
	client:      Netsync.Client `godot:"-"`,
	se:          endpoint.Endpoint `godot:"-"`,
	ce:          endpoint.Endpoint `godot:"-"`,
	link:        transport.Ring_Link `godot:"-"`,
	ring:        bool `godot:"-"`,
	opened:      bit_set[Netsync_Opened] `godot:"-"`,
	rng:         u32 `godot:"-"`,
	tick:        u32 `godot:"-"`,
	sync:        time.Duration `godot:"-"`,
	bytes0:      int `godot:"-"`,
	// messages: how many the client queued, the server took in order (and echoed, for a chat),
	// and the client took back in order; and the ones out of order, wrong or refused.
	msg_sent:    int `godot:"-"`,
	msg_got_s:   int `godot:"-"`,
	msg_got_c:   int `godot:"-"`,
	msg_bad:     int `godot:"-"`,
	msg_time:    time.Duration `godot:"-"`,
	msg_bytes:   int `godot:"-"`,
}

Netsync_Opened :: enum u8 {
	Sides,
	Link,
	Server,
	Client,
}

register_netsync :: proc() {
	c := godot.class(NetsyncOdin, "NetsyncOdin", "RefCounted", netsync_notification)
	godot.method(c, "setup", netsync_setup, {"count", "seed", "ring", "encrypted"})
	godot.method(c, "clear", netsync_free)
	godot.method(c, "step", netsync_step, {"moving"})
	godot.method(c, "finish", netsync_finish)
	godot.method(c, "positions", netsync_positions)
	godot.method(c, "sync_usec", netsync_sync_usec)
	godot.method(c, "wire_bytes", netsync_wire_bytes)
	godot.method(c, "messages", netsync_messages, {"ticks", "per_tick"})
	godot.method(c, "message_count", netsync_message_count)
	godot.method(c, "message_usec", netsync_message_usec)
	godot.method(c, "message_bytes", netsync_message_bytes)
}

netsync_notification :: proc(self: ^NetsyncOdin, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE { netsync_free(self) }
}

netsync_free :: proc(self: ^NetsyncOdin) {
	now := time.tick_now()._nsec
	if .Client in self.opened { endpoint.close(&self.ce, now) }
	if .Server in self.opened { endpoint.close(&self.se, now) }
	if .Link in self.opened { transport.ring_link_destroy(&self.link, context.allocator) }
	if .Sides in self.opened {
		Netsync.server_destroy(&self.server)
		Netsync.client_destroy(&self.client)
	}
	delete(self.server_ents)
	delete(self.client_ents)
	self^ = {}
}

// Message i of the client's stream: every third a chat line, the rest purchases. A chat's text is
// formatted into buf.
netsync_message :: proc(i: int, buf: []u8) -> Netsync_Msg {
	if i % 3 == 2 { return Netsync_Chat{text = fmt.bprintf(buf, "line %d: gg", i), channel = Netsync_Chat_Channel(i / 3 % 3)} }
	return Netsync_Purchase{item = u16(i * 7 % 4096), qty = u8(1 + i % 64)}
}

// Whether m is message i of the stream.
netsync_message_is :: proc(m: Netsync_Msg, i: int) -> bool {
	buf: [64]u8
	switch w in netsync_message(i, buf[:]) {
	case Netsync_Purchase:
		v, ok := m.(Netsync_Purchase)
		return ok && v == w
	case Netsync_Chat:
		v, ok := m.(Netsync_Chat)
		return ok && v.text == w.text && v.channel == w.channel
	}
	return false
}

// The server checks each message against the stream and echoes a chat line to its sender.
netsync_server_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	self := (^NetsyncOdin)(user)
	Netsync.server_event(&self.server, ev)
	for &m in Netsync.inbox(&self.server.inbox, Netsync_Msg) {
		if !netsync_message_is(m, self.msg_got_s) { self.msg_bad += 1 }
		self.msg_got_s += 1
		if _, is_chat := m.(Netsync_Chat); !is_chat { continue }
		if !Netsync.server_msg(&self.server, e, self.server.inbox.from, &m, time.tick_now()._nsec) { self.msg_bad += 1 }
	}
}

// The client checks each echo against the stream's chat lines, in order.
netsync_client_events :: proc(user: rawptr, e: ^endpoint.Endpoint, ev: endpoint.Event) {
	self := (^NetsyncOdin)(user)
	Netsync.client_event(&self.client, ev)
	for m in Netsync.inbox(&self.client.inbox, Netsync_Msg) {
		if !netsync_message_is(m, 3 * self.msg_got_c + 2) { self.msg_bad += 1 }
		self.msg_got_c += 1
	}
}

// Both endpoints poll and flush, the client first.
netsync_pump :: proc(self: ^NetsyncOdin) {
	now := time.tick_now()._nsec
	endpoint.poll(&self.ce, now)
	endpoint.flush(&self.ce, now)
	endpoint.poll(&self.se, now)
	endpoint.flush(&self.se, now)
}

// `count` entities on a 32-wide grid, and a connected server and client, over the Ring link or
// UDP on 127.0.0.1, encrypted or plaintext. False, with an engine error, when a side or the
// connection fails.
netsync_setup :: proc(self: ^NetsyncOdin, count: i64, seed: i64, ring: bool, encrypted: bool) -> bool {
	netsync_free(self)
	self.rng = u32(seed) | 1
	self.ring = ring
	n := int(count)
	self.server_ents = make(#soa[]Netsync_Ent, n)
	self.client_ents = make(#soa[]Netsync_Ent, n)
	self.server_ptrs, self.client_ptrs, self.max_n = {&self.server_ents}, {&self.client_ents}, {n}
	cd, cok := netsync_codec(Netsync.engine_log)
	if !cok { return false }
	self.codec = cd
	self.opened += {.Sides}
	if !Netsync.server_init(&self.server, &self.codec, self.max_n[:], self.server_ptrs[:], 1) ||
	   !Netsync.client_init(&self.client, &self.codec, self.max_n[:], self.client_ptrs[:]) {
		return false
	}
	// Ids come in order from a fresh server: entity i is id i on both sides.
	for i in 0 ..< n {
		id, sok := codec.server_spawn(&self.server.snap, 0)
		if !sok || int(id) != i {
			godot.error("odin: NetsyncOdin.setup: spawn %d gave id %d (ok %v)", i, id, sok)
			return false
		}
		self.server_ents[i].pos = {f32(i % 32), 0, f32(i / 32)}
	}
	kp, ok := crypto.keypair_generate()
	if !ok {
		godot.error("odin: NetsyncOdin.setup: no keypair")
		return false
	}
	cfg := endpoint.Config {
		security   = .Encrypted if encrypted else .Plaintext,
		build_hash = Netsync.build_hash(&self.codec, self.max_n[:]),
		channels   = Netsync.CHANNELS[:],
		max_conns  = 1,
		user       = self,
	}
	cfg.transport.log = Netsync.engine_log
	if ring {
		if !transport.ring_link_init(&self.link, 1024, transport.MTU_DEFAULT, context.allocator) {
			godot.error("odin: NetsyncOdin.setup: no Ring link")
			return false
		}
		self.opened += {.Link}
		cfg.transport.backend, cfg.transport.link = .Ring, &self.link
	} else {
		cfg.transport.backend, cfg.transport.bind = .Uring, transport.addr4(127, 0, 0, 1, 0)
	}
	scfg, ccfg := cfg, cfg
	scfg.role, scfg.keypair, scfg.on_event = .Server, kp, netsync_server_events
	ccfg.role, ccfg.server_public, ccfg.on_event, ccfg.transport.side = .Client, kp.public, netsync_client_events, 1
	if !endpoint.open(&self.se, scfg, context.allocator) { return false }
	self.opened += {.Server}
	if !endpoint.open(&self.ce, ccfg, context.allocator) { return false }
	self.opened += {.Client}
	to := transport.Addr{} if ring else transport.addr4(127, 0, 0, 1, transport.local(&self.se.t).port)
	if !endpoint.connect(&self.ce, to, nil, time.tick_now()._nsec) { return false }
	for _ in 0 ..< 500 {
		netsync_pump(self)
		if self.client.connected && self.server.is_live[0] { break }
		time.sleep(time.Millisecond)
	}
	if !self.client.connected || !self.server.is_live[0] {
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
	for &p in self.server_ents.pos[:len(self.server_ents)] {
		r := next_random(&self.rng)
		if i64(r % 100) >= moving { continue }
		p += {f32((r >> 8) % 7) - 3, 0, f32((r >> 16) % 7) - 3}
	}
	start := time.tick_now()
	defer self.sync += time.tick_since(start)
	now := start._nsec
	if !Netsync.server_tick(&self.server, &self.se, now) { return }
	endpoint.flush(&self.se, now)
	// Loopback UDP is not instant: the client polls until the tick lands, at most 10k times.
	for spin := 0; spin < 10_000 && self.client.snap.newest != self.server.snap.tick; spin += 1 {
		endpoint.poll(&self.ce, time.tick_now()._nsec)
	}
	now = time.tick_now()._nsec
	// The client's tick packet: a spectator's, with the ack of the tick it applied.
	self.tick += 1
	Netsync.client_send_input(&self.client, &self.ce, nil, self.tick, now)
	endpoint.flush(&self.ce, now)
	endpoint.poll(&self.se, now)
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
	n := len(self.server_ents)
	return self.client.snap.newest == self.server.snap.tick && len(self.client_ents) == n &&
		mem.compare(mem.slice_to_bytes(self.client_ents.pos[:n]), mem.slice_to_bytes(self.server_ents.pos[:n])) == 0
}

// After the snapshot ticks: `ticks` more ticks with nothing moving, the client queuing `per_tick`
// messages a tick, then up to 500 ms for the last echo. Whether every message reached the server
// and every chat line came back, each in order and equal, no batch and no send refused. The time and
// the bytes on the wire cover the whole run, the idle ticks included.
netsync_messages :: proc(self: ^NetsyncOdin, ticks: i64, per_tick: i64) -> bool {
	if .Client not_in self.opened { return false }
	bytes0 := self.se.t.stats.tx_bytes + self.ce.t.stats.tx_bytes
	start := time.tick_now()
	buf: [64]u8
	for _ in 0 ..< ticks {
		for _ in 0 ..< per_tick {
			m := netsync_message(self.msg_sent, buf[:])
			if !Netsync.client_msg(&self.client, &self.ce, &m, time.tick_now()._nsec) { self.msg_bad += 1 }
			self.msg_sent += 1
		}
		netsync_step(self, 0)
	}
	want_c := self.msg_sent / 3
	for _ in 0 ..< 500 {
		if self.msg_got_s == self.msg_sent && self.msg_got_c == want_c { break }
		netsync_step(self, 0)
		netsync_pump(self)
		time.sleep(time.Millisecond)
	}
	self.msg_time = time.tick_since(start)
	self.msg_bytes = self.se.t.stats.tx_bytes + self.ce.t.stats.tx_bytes - bytes0
	refused := self.client.msgs.refused + self.server.msgs[0].refused
	blocked := self.client.msgs.blocked + self.server.msgs[0].blocked
	ok := self.msg_got_s == self.msg_sent && self.msg_got_c == want_c && self.msg_bad == 0 && refused == 0 && blocked == 0
	if !ok {
		godot.error(
			"odin: NetsyncOdin.messages: sent %d, server took %d, client took %d of %d, %d wrong, %d refused, %d sends blocked",
			self.msg_sent, self.msg_got_s, self.msg_got_c, want_c, self.msg_bad, refused, blocked,
		)
	}
	return ok
}

// Messages carried: the client's, and the server's echoes.
netsync_message_count :: proc(self: ^NetsyncOdin) -> i64 { return i64(self.msg_got_s + self.msg_got_c) }
netsync_message_usec :: proc(self: ^NetsyncOdin) -> i64 { return i64(time.duration_microseconds(self.msg_time)) }
netsync_message_bytes :: proc(self: ^NetsyncOdin) -> i64 { return i64(self.msg_bytes) }

netsync_positions :: proc(self: ^NetsyncOdin) -> godot.PackedVector3Array { return godot.packed_of_vector3(self.client_ents.pos[:len(self.client_ents)]) }
netsync_sync_usec :: proc(self: ^NetsyncOdin) -> i64 { return i64(time.duration_microseconds(self.sync)) }
// Datagram bytes both endpoints sent since the connection, wire's headers, acks and tags
// included, IP and UDP headers not.
netsync_wire_bytes :: proc(self: ^NetsyncOdin) -> i64 {
	return i64(self.se.t.stats.tx_bytes + self.ce.t.stats.tx_bytes - self.bytes0)
}
