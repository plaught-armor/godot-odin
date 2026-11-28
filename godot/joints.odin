// Bulk work on bare PhysicsServer3D joints: one joint RID per pair of bodies, with no PinJoint3D,
// HingeJoint3D, SliderJoint3D, ConeTwistJoint3D or Generic6DOFJoint3D node, made, tuned and freed
// over slices.
//
// The PhysicsServer3D has no call that takes many joints at once, so each proc is one server call
// per joint; what it saves is the node, whose every parameter write goes through the node's own
// setter and a Variant call from GDScript before the server hears of it. On 4.7-stable, giving
// each hinge a new upper limit every frame costs about 50 cycles a joint here against 320 for
// HingeJoint3D nodes tuned from GDScript, at 1000 joints and at 10000 (`bench/project/joint_bench.gd`).
package godot

// Makes a joint of `type` between `bodies_a[i]` and `bodies_b[i]` into `out[i]`, each body's
// anchor at `frames_a[i]` and `frames_b[i]`, in that body's own space. A pin joint takes only the
// frames' origins; the others take the whole frame. The lengths must match. Each joint starts with the server's defaults for its type.
// Free with `joints_free_3d`.
joints_make_3d :: proc "contextless" (type: PhysicsServer3D_JointType, bodies_a, bodies_b: []RID, frames_a, frames_b: []Transform3D, out: []RID) {
	n := len(out)
	assert_contextless(len(bodies_a) == n && len(bodies_b) == n && len(frames_a) == n && len(frames_b) == n, "joints_make_3d: lengths differ")
	ps := physics_server3d_singleton()
	for &j, i in out {
		j = physics_server3d_joint_create(ps)
		a, b, fa, fb := bodies_a[i], bodies_b[i], frames_a[i], frames_b[i]
		#partial switch type {
		case .JOINT_TYPE_PIN:        physics_server3d_joint_make_pin(ps, j, a, fa.origin, b, fb.origin)
		case .JOINT_TYPE_HINGE:      physics_server3d_joint_make_hinge(ps, j, a, fa, b, fb)
		case .JOINT_TYPE_SLIDER:     physics_server3d_joint_make_slider(ps, j, a, fa, b, fb)
		case .JOINT_TYPE_CONE_TWIST: physics_server3d_joint_make_cone_twist(ps, j, a, fa, b, fb)
		case .JOINT_TYPE_6DOF:       physics_server3d_joint_make_generic_6dof(ps, j, a, fa, b, fb)
		case:                        fail("odin: joints_make_3d", "the type is not a pin, hinge, slider, cone twist or 6DOF joint")
		}
	}
}

joints_free_3d :: proc "contextless" (joints: []RID) {
	ps := physics_server3d_singleton()
	for j in joints { physics_server3d_free_rid(ps, j) }
}

// Whether each joint's two bodies may collide with each other.
joints_disable_collisions_3d :: proc "contextless" (joints: []RID, disable: bool) {
	ps := physics_server3d_singleton()
	for j in joints { physics_server3d_joint_disable_collisions_between_bodies(ps, j, disable) }
}

// Each procedure below takes a slice of joints of one type and a slice of values of the same
// length, the value at `i` for the joint at `i`. Sub-slices of both serve for a range of joints.
// Angles are in radians, as the server takes them.

pin_joints_set_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_PinJointParam, values: []f32) {
	assert_contextless(len(joints) == len(values), "pin_joints_set_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { physics_server3d_pin_joint_set_param(ps, j, param, f64(values[i])) }
}

pin_joints_get_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_PinJointParam, out: []f32) {
	assert_contextless(len(joints) == len(out), "pin_joints_get_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { out[i] = f32(physics_server3d_pin_joint_get_param(ps, j, param)) }
}

hinge_joints_set_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_HingeJointParam, values: []f32) {
	assert_contextless(len(joints) == len(values), "hinge_joints_set_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { physics_server3d_hinge_joint_set_param(ps, j, param, f64(values[i])) }
}

hinge_joints_get_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_HingeJointParam, out: []f32) {
	assert_contextless(len(joints) == len(out), "hinge_joints_get_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { out[i] = f32(physics_server3d_hinge_joint_get_param(ps, j, param)) }
}

hinge_joints_set_flags_3d :: proc "contextless" (joints: []RID, flag: PhysicsServer3D_HingeJointFlag, enabled: []bool) {
	assert_contextless(len(joints) == len(enabled), "hinge_joints_set_flags_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { physics_server3d_hinge_joint_set_flag(ps, j, flag, enabled[i]) }
}

slider_joints_set_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_SliderJointParam, values: []f32) {
	assert_contextless(len(joints) == len(values), "slider_joints_set_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { physics_server3d_slider_joint_set_param(ps, j, param, f64(values[i])) }
}

// Godot Physics on 4.7 cannot read a slider joint's parameters: its getter checks for a cone twist
// joint, logs an error and returns 0 for each. 4.8 fixed it.
slider_joints_get_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_SliderJointParam, out: []f32) {
	assert_contextless(len(joints) == len(out), "slider_joints_get_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { out[i] = f32(physics_server3d_slider_joint_get_param(ps, j, param)) }
}

cone_twist_joints_set_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_ConeTwistJointParam, values: []f32) {
	assert_contextless(len(joints) == len(values), "cone_twist_joints_set_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { physics_server3d_cone_twist_joint_set_param(ps, j, param, f64(values[i])) }
}

cone_twist_joints_get_params_3d :: proc "contextless" (joints: []RID, param: PhysicsServer3D_ConeTwistJointParam, out: []f32) {
	assert_contextless(len(joints) == len(out), "cone_twist_joints_get_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { out[i] = f32(physics_server3d_cone_twist_joint_get_param(ps, j, param)) }
}

// A 6DOF joint's parameters and flags are per axis, `axis` of the joint's frame.
generic_6dof_joints_set_params_3d :: proc "contextless" (joints: []RID, axis: Vector3_Axis, param: PhysicsServer3D_G6DOFJointAxisParam, values: []f32) {
	assert_contextless(len(joints) == len(values), "generic_6dof_joints_set_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { physics_server3d_generic_6dof_joint_set_param(ps, j, axis, param, f64(values[i])) }
}

generic_6dof_joints_get_params_3d :: proc "contextless" (joints: []RID, axis: Vector3_Axis, param: PhysicsServer3D_G6DOFJointAxisParam, out: []f32) {
	assert_contextless(len(joints) == len(out), "generic_6dof_joints_get_params_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { out[i] = f32(physics_server3d_generic_6dof_joint_get_param(ps, j, axis, param)) }
}

generic_6dof_joints_set_flags_3d :: proc "contextless" (joints: []RID, axis: Vector3_Axis, flag: PhysicsServer3D_G6DOFJointAxisFlag, enabled: []bool) {
	assert_contextless(len(joints) == len(enabled), "generic_6dof_joints_set_flags_3d: lengths differ")
	ps := physics_server3d_singleton()
	for j, i in joints { physics_server3d_generic_6dof_joint_set_flag(ps, j, axis, flag, enabled[i]) }
}
