// Short names for the GLTFSkin procs of package godot: `gltf_skin.get_godot_skin(...)` is
// `godot.gltf_skin_get_godot_skin(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_skin

import "../../godot"

GLTFSkin :: godot.GLTFSkin

get_godot_skin        :: godot.gltf_skin_get_godot_skin
get_inverse_binds     :: godot.gltf_skin_get_inverse_binds
get_joint_i_to_bone_i :: godot.gltf_skin_get_joint_i_to_bone_i
get_joint_i_to_name   :: godot.gltf_skin_get_joint_i_to_name
get_joints            :: godot.gltf_skin_get_joints
get_joints_original   :: godot.gltf_skin_get_joints_original
get_non_joints        :: godot.gltf_skin_get_non_joints
get_roots             :: godot.gltf_skin_get_roots
get_skeleton          :: godot.gltf_skin_get_skeleton
get_skin_root         :: godot.gltf_skin_get_skin_root
set_godot_skin        :: godot.gltf_skin_set_godot_skin
set_inverse_binds     :: godot.gltf_skin_set_inverse_binds
set_joint_i_to_bone_i :: godot.gltf_skin_set_joint_i_to_bone_i
set_joint_i_to_name   :: godot.gltf_skin_set_joint_i_to_name
set_joints            :: godot.gltf_skin_set_joints
set_joints_original   :: godot.gltf_skin_set_joints_original
set_non_joints        :: godot.gltf_skin_set_non_joints
set_roots             :: godot.gltf_skin_set_roots
set_skeleton          :: godot.gltf_skin_set_skeleton
set_skin_root         :: godot.gltf_skin_set_skin_root
