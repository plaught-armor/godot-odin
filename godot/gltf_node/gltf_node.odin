// Short names for the GLTFNode procs of package godot: `gltf_node.append_child_index(...)` is
// `godot.gltf_node_append_child_index(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_node

import "../../godot"

GLTFNode :: godot.GLTFNode

append_child_index  :: godot.gltf_node_append_child_index
get_additional_data :: godot.gltf_node_get_additional_data
get_camera          :: godot.gltf_node_get_camera
get_children        :: godot.gltf_node_get_children
get_height          :: godot.gltf_node_get_height
get_light           :: godot.gltf_node_get_light
get_mesh            :: godot.gltf_node_get_mesh
get_original_name   :: godot.gltf_node_get_original_name
get_parent          :: godot.gltf_node_get_parent
get_position        :: godot.gltf_node_get_position
get_rotation        :: godot.gltf_node_get_rotation
get_scale           :: godot.gltf_node_get_scale
get_scene_node_path :: godot.gltf_node_get_scene_node_path
get_skeleton        :: godot.gltf_node_get_skeleton
get_skin            :: godot.gltf_node_get_skin
get_visible         :: godot.gltf_node_get_visible
get_xform           :: godot.gltf_node_get_xform
set_additional_data :: godot.gltf_node_set_additional_data
set_camera          :: godot.gltf_node_set_camera
set_children        :: godot.gltf_node_set_children
set_height          :: godot.gltf_node_set_height
set_light           :: godot.gltf_node_set_light
set_mesh            :: godot.gltf_node_set_mesh
set_original_name   :: godot.gltf_node_set_original_name
set_parent          :: godot.gltf_node_set_parent
set_position        :: godot.gltf_node_set_position
set_rotation        :: godot.gltf_node_set_rotation
set_scale           :: godot.gltf_node_set_scale
set_skeleton        :: godot.gltf_node_set_skeleton
set_skin            :: godot.gltf_node_set_skin
set_visible         :: godot.gltf_node_set_visible
set_xform           :: godot.gltf_node_set_xform
