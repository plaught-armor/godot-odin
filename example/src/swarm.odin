// A crowd of rigid bodies drawn as one MultiMesh, the physics batch and the MultiMesh batch put
// together: no node per body, one direct-state read per body and one buffer send per physics tick.
package example

import gde "../../gdextension"
import "../../godot"
import "../../godot/basis"
import "../../godot/multi_mesh"
import "../../godot/multi_mesh_instance_3d"
import "../../godot/node_3d"
import "../../godot/physics_server_3d"
import "../../godot/resource"
import "../../godot/transform3d"
import "../../godot/world_3d"

// A MultiMeshInstance3D that owns `count` rigid spheres of radius 0.5 and draws each with its
// multimesh's mesh. The bodies are server RIDs alone, with no node each. They are made when the
// swarm enters the tree, in columns of 10 by 10 two metres apart above where the swarm stands, and
// freed when it leaves. The swarm then sets itself top-level at the world origin, so the bodies'
// world transforms serve as the instance transforms with no conversion. Every physics tick reads
// the transforms through the bodies' direct states and sends them in one Multimesh_Batch; with
// physics interpolation on, the MultiMeshInstance3D has its multimesh blend them between ticks.
// The scene gives the floor.
Swarm :: struct {
	// Bodies made on entering the tree.
	count:      i64 `range:"1,100000"`,
	// Physics ticks sent so far.
	synced:     i64 `godot:"readonly"`,
	bodies:     []godot.RID `godot:"-"`,
	states:     []godot.PhysicsDirectBodyState3D `godot:"-"`,
	transforms: []godot.Transform3D `godot:"-"`,
	shape:      godot.RID `godot:"-"`,
	batch:      godot.Multimesh_Batch `godot:"-"`,
}

register_swarm :: proc() {
	s := godot.class(Swarm, "Swarm", "MultiMeshInstance3D")
	godot.fields(s, &Swarm{count = 1000})
	godot.override_node_enter_tree(s, swarm_enter_tree)
	godot.override_node_exit_tree(s, swarm_exit_tree)
	godot.override_node_physics_process(s, swarm_physics_process)
	godot.method(s, "sync", swarm_sync)
	godot.method(s, "body", swarm_body, {"index"})
}

swarm_enter_tree :: proc(self: ^Swarm) {
	node := godot.Node3D(godot.object_of(self))
	mm := multi_mesh_instance_3d.get_multimesh(godot.MultiMeshInstance3D(node))
	if mm == nil {
		godot.error("Swarm: no multimesh to draw the bodies with")
		return
	}
	defer godot.release(mm)
	n := int(max(self.count, 0))
	start := node_3d.get_global_transform(node).origin
	node_3d.set_as_top_level(node, true)
	node_3d.set_global_transform(node, transform3d.new())
	// The format changes only on an empty multimesh.
	multi_mesh.set_instance_count(mm, 0)
	multi_mesh.set_transform_format(mm, .TRANSFORM_3D)
	multi_mesh.set_instance_count(mm, i64(n))
	self.batch = godot.multimesh_batch_make(resource.get_rid(godot.Resource(mm)), n, false, multi_mesh.is_using_colors(mm), multi_mesh.is_using_custom_data(mm), allocate = false)
	self.bodies = make([]godot.RID, n)
	self.states = make([]godot.PhysicsDirectBodyState3D, n)
	self.transforms = make([]godot.Transform3D, n)
	ps := physics_server_3d.singleton()
	self.shape = physics_server_3d.sphere_shape_create(ps)
	radius := godot.variant(f64(0.5))
	physics_server_3d.shape_set_data(ps, self.shape, radius)
	world := node_3d.get_world_3d(node)
	space := world_3d.get_space(world)
	godot.release(world)
	// The transforms slice holds the starting places until the first physics frame reads over them.
	for &t, i in self.transforms { t = {basis.new(), start + {f32(i % 10) * 2, f32(i / 100) * 2, f32(i / 10 % 10) * 2}} }
	godot.physics_bodies_make_3d(space, self.shape, .BODY_MODE_RIGID, self.transforms, self.bodies)
	godot.physics_body_states_3d(self.bodies, self.states)
}

swarm_exit_tree :: proc(self: ^Swarm) {
	ps := physics_server_3d.singleton()
	godot.physics_bodies_free_3d(self.bodies)
	if self.shape != {} { physics_server_3d.free_rid(ps, self.shape) }
	delete(self.bodies)
	delete(self.states)
	delete(self.transforms)
	godot.multimesh_batch_destroy(&self.batch)
	self.bodies, self.states, self.transforms, self.shape, self.synced = nil, nil, nil, {}, 0
}

swarm_physics_process :: proc(self: ^Swarm, delta: f64) { swarm_sync(self) }

// Reads every body's transform and sends them all as the instances; the first send teleports, so
// the instances do not blend up from the origin.
swarm_sync :: proc(self: ^Swarm) {
	if len(self.bodies) == 0 { return }
	godot.physics_get_transforms_3d(self.states, self.transforms)
	godot.multimesh_put_transforms(&self.batch, 0, self.transforms)
	godot.multimesh_batch_send(&self.batch, teleport = self.synced == 0)
	self.synced += 1
}

// The RID of body `index`, for the physics server's own calls; an empty RID out of range.
swarm_body :: proc(self: ^Swarm, index: i64) -> godot.RID {
	return self.bodies[index] if index >= 0 && index < i64(len(self.bodies)) else {}
}
