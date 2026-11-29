// Short names for the GLTFLight procs of package godot: `gltf_light.from_dictionary(...)` is
// `godot.gltf_light_from_dictionary(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_light

import "../../godot"

GLTFLight :: godot.GLTFLight

from_dictionary      :: godot.gltf_light_from_dictionary
from_node            :: godot.gltf_light_from_node
get_additional_data  :: godot.gltf_light_get_additional_data
get_color            :: godot.gltf_light_get_color
get_inner_cone_angle :: godot.gltf_light_get_inner_cone_angle
get_intensity        :: godot.gltf_light_get_intensity
get_light_type       :: godot.gltf_light_get_light_type
get_outer_cone_angle :: godot.gltf_light_get_outer_cone_angle
get_range            :: godot.gltf_light_get_range
set_additional_data  :: godot.gltf_light_set_additional_data
set_color            :: godot.gltf_light_set_color
set_inner_cone_angle :: godot.gltf_light_set_inner_cone_angle
set_intensity        :: godot.gltf_light_set_intensity
set_light_type       :: godot.gltf_light_set_light_type
set_outer_cone_angle :: godot.gltf_light_set_outer_cone_angle
set_range            :: godot.gltf_light_set_range
to_dictionary        :: godot.gltf_light_to_dictionary
to_node              :: godot.gltf_light_to_node
