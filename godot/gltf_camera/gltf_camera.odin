// Short names for the GLTFCamera procs of package godot: `gltf_camera.from_dictionary(...)` is
// `godot.gltf_camera_from_dictionary(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_camera

import "../../godot"

GLTFCamera :: godot.GLTFCamera

from_dictionary :: godot.gltf_camera_from_dictionary
from_node       :: godot.gltf_camera_from_node
get_depth_far   :: godot.gltf_camera_get_depth_far
get_depth_near  :: godot.gltf_camera_get_depth_near
get_fov         :: godot.gltf_camera_get_fov
get_perspective :: godot.gltf_camera_get_perspective
get_size_mag    :: godot.gltf_camera_get_size_mag
set_depth_far   :: godot.gltf_camera_set_depth_far
set_depth_near  :: godot.gltf_camera_set_depth_near
set_fov         :: godot.gltf_camera_set_fov
set_perspective :: godot.gltf_camera_set_perspective
set_size_mag    :: godot.gltf_camera_set_size_mag
to_dictionary   :: godot.gltf_camera_to_dictionary
to_node         :: godot.gltf_camera_to_node
