// Short names for the GLTFSkeleton procs of package godot: `gltf_skeleton.get_bone_attachment(...)` is
// `godot.gltf_skeleton_get_bone_attachment(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_skeleton

import "../../godot"

GLTFSkeleton :: godot.GLTFSkeleton

get_bone_attachment       :: godot.gltf_skeleton_get_bone_attachment
get_bone_attachment_count :: godot.gltf_skeleton_get_bone_attachment_count
get_godot_bone_node       :: godot.gltf_skeleton_get_godot_bone_node
get_godot_skeleton        :: godot.gltf_skeleton_get_godot_skeleton
get_joints                :: godot.gltf_skeleton_get_joints
get_roots                 :: godot.gltf_skeleton_get_roots
get_unique_names          :: godot.gltf_skeleton_get_unique_names
set_godot_bone_node       :: godot.gltf_skeleton_set_godot_bone_node
set_joints                :: godot.gltf_skeleton_set_joints
set_roots                 :: godot.gltf_skeleton_set_roots
set_unique_names          :: godot.gltf_skeleton_set_unique_names
