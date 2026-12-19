package demos

import "core:mem"
import "core:time"
import "../../godot"
import "../../godot/Array"
import "../../godot/ENetConnection"

// Snapshot sync, side C of `project/netsync/netsync_check.gd`: a server column of positions sent
// through godot/netsync.odin to a client over a real ENetConnection pair on 127.0.0.1, as deltas
// against the client's last acked tick. The check runs the same moves through a
// MultiplayerSynchronizer per entity (A) and through GDScript packing deltas into a
// PackedByteArray (B), and compares bytes on the wire and sync time per tick.
Netsync :: struct {
	server_pos:    [dynamic]godot.Vector3 `godot:"-"`,
	client_pos:    [dynamic]godot.Vector3 `godot:"-"`,
	server_cols:   [1]godot.Net_Column `godot:"-"`,
	client_cols:   [1]godot.Net_Column `godot:"-"`,
	server_schema: godot.Net_Schema `godot:"-"`,
	client_schema: godot.Net_Schema `godot:"-"`,
	server:        godot.Net_Server `godot:"-"`,
	client:        godot.Net_Client `godot:"-"`,
	peer:          godot.Net_Peer `godot:"-"`,
	srv:           godot.ENetConnection `godot:"-"`,
	cli:           godot.ENetConnection `godot:"-"`,
	speer:         godot.ENetPacketPeer `godot:"-"`,
	cpeer:         godot.ENetPacketPeer `godot:"-"`,
	pkt:           [dynamic]u8 `godot:"-"`,
	rng:           u32 `godot:"-"`,
	sync:          time.Duration `godot:"-"`,
	wire:          f64 `godot:"-"`,
}

register_netsync :: proc() {
	c := godot.class(Netsync, "NetsyncOdin", "RefCounted", netsync_notification)
	godot.method(c, "setup", netsync_setup, {"count", "seed"})
	godot.method(c, "clear", netsync_free)
	godot.method(c, "step", netsync_step, {"moving"})
	godot.method(c, "finish", netsync_finish)
	godot.method(c, "positions", netsync_positions)
	godot.method(c, "sync_usec", netsync_sync_usec)
	godot.method(c, "wire_bytes", netsync_wire_bytes)
}

netsync_notification :: proc(self: ^Netsync, what: i64) {
	if what == PREDELETE { netsync_free(self) }
}

netsync_free :: proc(self: ^Netsync) {
	godot.net_server_destroy(&self.server)
	godot.net_client_destroy(&self.client)
	godot.net_schema_destroy(&self.server_schema)
	godot.net_schema_destroy(&self.client_schema)
	delete(self.server_pos)
	delete(self.client_pos)
	delete(self.pkt)
	if self.cpeer != nil { godot.release(self.cpeer) }
	for conn in ([2]godot.ENetConnection{self.srv, self.cli}) {
		if conn == nil { continue }
		ENetConnection.destroy(conn)
		godot.release(conn)
	}
	self^ = {}
}

NETSYNC_RECEIVE :: 3
NETSYNC_CONNECT :: 1

// The next event on `conn`: its type, its peer, and for a receive the packet's bytes in `out`.
netsync_service :: proc(conn: godot.ENetConnection, timeout: i64, out: ^[dynamic]u8) -> (kind: i64, peer: godot.ENetPacketPeer) {
	ev := ENetConnection.service(conn, timeout)
	defer Array.destroy(&ev)
	kind = godot.from_variant(i64, godot.array_at(&ev, 0))
	if kind <= 0 { return }
	peer = godot.from_variant(godot.ENetPacketPeer, godot.array_at(&ev, 1))
	if kind == NETSYNC_RECEIVE {
		pba := godot.packet_peer_get_packet(godot.PacketPeer(peer))
		defer godot.packed_byte_array_destroy(&pba)
		bytes := godot.packed_read_byte(&pba)
		resize(out, len(bytes))
		copy(out[:], bytes)
	}
	return
}

// `count` entities on a 32-wide grid, and a connected server and client. False, with an engine
// error, when the hosts or the connection fail.
netsync_setup :: proc(self: ^Netsync, count: i64, seed: i64) -> bool {
	netsync_free(self)
	self.rng = u32(seed) | 1
	resize(&self.server_pos, int(count))
	for &p, i in self.server_pos { p = {f32(i % 32), 0, f32(i / 32)} }
	self.server_cols = {godot.net_column("pos", &self.server_pos, godot.pod_vector3)}
	self.client_cols = {godot.net_column("pos", &self.client_pos, godot.pod_vector3)}
	ok1, ok2: bool
	self.server_schema, ok1 = godot.net_schema(self.server_cols[:])
	self.client_schema, ok2 = godot.net_schema(self.client_cols[:])
	if !ok1 || !ok2 { return false }
	self.server.schema = &self.server_schema
	self.client.schema = &self.client_schema
	self.srv = godot.construct(godot.ENetConnection)
	self.cli = godot.construct(godot.ENetConnection)
	host := godot.intern_text("127.0.0.1")
	if ENetConnection.create_host_bound(self.srv, host, 0, 4, godot.NET_CHANNELS, 0, 0) != .OK ||
	   ENetConnection.create_host(self.cli, 1, godot.NET_CHANNELS, 0, 0) != .OK {
		godot.error("odin: NetsyncOdin.setup: ENet refused a host")
		return false
	}
	self.cpeer = ENetConnection.connect_to_host(self.cli, host, ENetConnection.get_local_port(self.srv), godot.NET_CHANNELS, 0)
	connected := false
	for _ in 0 ..< 500 {
		if k, p := netsync_service(self.srv, 1, &self.pkt); k == NETSYNC_CONNECT { self.speer = p }
		if k, _ := netsync_service(self.cli, 1, &self.pkt); k == NETSYNC_CONNECT { connected = true }
		if self.speer != nil && connected { break }
	}
	if self.speer == nil || !connected {
		godot.error("odin: NetsyncOdin.setup: no connection on 127.0.0.1 in 500 ms")
		return false
	}
	ENetConnection.pop_statistic(self.srv, .HOST_TOTAL_SENT_DATA)
	ENetConnection.pop_statistic(self.cli, .HOST_TOTAL_SENT_DATA)
	return true
}

// Moves about `moving` percent of the entities, as the check's GDScript does from the same seed,
// then syncs one tick: capture, encode, send, the client's receive, apply and ack, and the
// server's receive of acks. Only the sync is timed.
netsync_step :: proc(self: ^Netsync, moving: i64) {
	for &p in self.server_pos {
		r := next_random(&self.rng)
		if i64(r % 100) >= moving { continue }
		p += {f32((r >> 8) % 7) - 3, 0, f32((r >> 16) % 7) - 3}
	}
	start := time.tick_now()
	defer self.sync += time.tick_since(start)
	if !godot.net_server_capture(&self.server) { return }
	full := godot.net_server_encode(&self.server, &self.peer, &self.pkt)
	godot.net_send(self.speer, self.pkt[:], full)
	ENetConnection.flush(self.srv)
	netsync_drain(self)
}

netsync_drain :: proc(self: ^Netsync) {
	for {
		k, _ := netsync_service(self.cli, 0, &self.pkt)
		if k <= 0 { break }
		if k == NETSYNC_RECEIVE { godot.net_client_apply(&self.client, self.pkt[:]) }
	}
	if self.client.newest != 0 {
		ack: [godot.NET_ACK_BYTES]u8
		godot.net_client_ack(&self.client, &ack)
		godot.net_send(self.cpeer, ack[:], false)
		ENetConnection.flush(self.cli)
	}
	for {
		k, _ := netsync_service(self.srv, 0, &self.pkt)
		if k <= 0 { break }
		if k == NETSYNC_RECEIVE { godot.net_server_ack(&self.server, &self.peer, self.pkt[:]) }
	}
	self.wire += ENetConnection.pop_statistic(self.srv, .HOST_TOTAL_SENT_DATA)
	self.wire += ENetConnection.pop_statistic(self.cli, .HOST_TOTAL_SENT_DATA)
}

// Waits up to 500 ms for the client to reach the server's newest tick. Whether its positions then
// equal the server's, bit for bit.
netsync_finish :: proc(self: ^Netsync) -> bool {
	for _ in 0 ..< 500 {
		if self.client.newest == self.server.tick { break }
		time.sleep(time.Millisecond)
		netsync_drain(self)
	}
	return self.client.newest == self.server.tick && len(self.client_pos) == len(self.server_pos) &&
		mem.compare(mem.slice_to_bytes(self.client_pos[:]), mem.slice_to_bytes(self.server_pos[:])) == 0
}

netsync_positions :: proc(self: ^Netsync) -> godot.PackedVector3Array { return godot.packed_of_vector3(self.client_pos[:]) }
netsync_sync_usec :: proc(self: ^Netsync) -> i64 { return i64(time.duration_microseconds(self.sync)) }
// Bytes both hosts sent, ENet's headers and acks included.
netsync_wire_bytes :: proc(self: ^Netsync) -> i64 { return i64(self.wire) }
