package demos

import "../../godot"
import "../../godot/Array"

// Draws a crowd of rigid bodies, server RIDs with no node each, as the instances of one MultiMesh.
// Each physics tick, `sync` reads every body's transform through its direct state, fetched once at
// `setup`, and sends them all in one buffer. The scene owns the bodies; `project/swarm/swarm_sim.gd`
// does the same in GDScript.
Swarm :: struct {
	states:     []godot.PhysicsDirectBodyState3D `godot:"-"`,
	transforms: []godot.Transform3D `godot:"-"`,
	batch:      godot.Multimesh_Batch `godot:"-"`,
	// Whether a sync has been sent since `setup`: the first teleports.
	sent:       bool `godot:"-"`,
}

register_swarm :: proc() {
	c := godot.class(Swarm, "SwarmOdin", "RefCounted", swarm_notification)
	godot.method(c, "setup", swarm_setup, {"bodies", "multimesh"})
	godot.method(c, "sync", swarm_sync)
}

swarm_notification :: proc(self: ^Swarm, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE { swarm_free(self) }
}

swarm_free :: proc(self: ^Swarm) {
	delete(self.states)
	delete(self.transforms)
	godot.multimesh_batch_destroy(&self.batch)
	self.states, self.transforms, self.sent = nil, nil, false
}

// Takes `bodies`, an Array of body RIDs each in a space, and `multimesh`, a 3D multimesh with one
// instance per body, no colors and no custom data, and turns on its physics interpolation.
swarm_setup :: proc(self: ^Swarm, bodies: godot.Array, multimesh: godot.RID) {
	swarm_free(self)
	a := bodies
	vs := Array.read(&a)
	rids := make([]godot.RID, len(vs), context.temp_allocator)
	for &v, i in vs { rids[i] = godot.from_variant(godot.RID, &v) }
	self.states = make([]godot.PhysicsDirectBodyState3D, len(rids))
	self.transforms = make([]godot.Transform3D, len(rids))
	godot.physics_body_states_3d(rids, self.states)
	self.batch = godot.multimesh_batch_make(multimesh, len(rids), allocate = false, interpolated = true)
}

// Sends every body's transform as its instance. Call it from `_physics_process`.
swarm_sync :: proc(self: ^Swarm) {
	godot.physics_get_transforms_3d(self.states, self.transforms)
	godot.multimesh_put_transforms(&self.batch, 0, self.transforms)
	godot.multimesh_batch_send(&self.batch, teleport = !self.sent)
	self.sent = true
}
