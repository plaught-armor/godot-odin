// Engine virtuals that pass addresses: an array to read or fill, a value to set, and one of the
// engine's own structures.
package example

import "../../godot"

// A stream whose bytes come back in the order they went in.
Loop_Stream :: struct {
	bytes: [16]u8,
	used:  i64,
}

loop_put :: proc(self: ^Loop_Stream, data: [^]u8, bytes: i64, r_sent: ^i32) -> godot.Error {
	n := min(bytes, len(self.bytes) - self.used)
	copy(self.bytes[self.used:], data[:n])
	self.used += n
	r_sent^ = i32(n)
	return .OK if n == bytes else .ERR_OUT_OF_MEMORY
}

loop_get :: proc(self: ^Loop_Stream, r_buffer: [^]u8, r_bytes: i64, r_received: ^i32) -> godot.Error {
	n := min(r_bytes, self.used)
	copy(r_buffer[:n], self.bytes[:n])
	copy(self.bytes[:], self.bytes[n:self.used])
	self.used -= n
	r_received^ = i32(n)
	return .OK if n == r_bytes else .ERR_FILE_EOF
}

// Holds one packet, which the engine reads where it lies.
Loop_Packet :: struct {
	bytes: [16]u8,
	used:  i32,
}

packet_put :: proc(self: ^Loop_Packet, buffer: [^]u8, buffer_size: i64) -> godot.Error {
	if buffer_size > len(self.bytes) { return .ERR_OUT_OF_MEMORY }
	copy(self.bytes[:], buffer[:buffer_size])
	self.used = i32(buffer_size)
	return .OK
}

packet_get :: proc(self: ^Loop_Packet, r_buffer: ^[^]u8, r_buffer_size: ^i32) -> godot.Error {
	r_buffer^ = raw_data(self.bytes[:])
	r_buffer_size^ = self.used
	return .OK
}

// A physics space that holds only the floor, y = 0.
Floor_Space :: struct {}

floor_ray :: proc(
	self: ^Floor_Space, from, to: godot.Vector3, mask: i64, bodies, areas, from_inside, back_faces, pick: bool,
	r_result: ^godot.PhysicsServer3DExtensionRayResult,
) -> bool {
	if from.y <= 0 || to.y >= 0 { return false }
	r_result^ = {
		position   = from + (to - from) * (from.y / (from.y - to.y)),
		normal     = {0, 1, 0},
		collider   = godot.Object(godot.object_of(self)),
		shape      = 3,
		face_index = 9,
	}
	return true
}

register_native :: proc() {
	s := godot.class(Loop_Stream, "LoopStream", "StreamPeerExtension")
	godot.override_stream_peer_extension_put_data(s, loop_put)
	godot.override_stream_peer_extension_get_data(s, loop_get)
	p := godot.class(Loop_Packet, "LoopPacket", "PacketPeerExtension")
	godot.override_packet_peer_extension_put_packet(p, packet_put)
	godot.override_packet_peer_extension_get_packet(p, packet_get)
	f := godot.class(Floor_Space, "FloorSpace", "PhysicsDirectSpaceState3DExtension")
	godot.override_physics_direct_space_state3d_extension_intersect_ray(f, floor_ray)
}
