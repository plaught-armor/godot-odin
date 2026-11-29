// Short names for the ReflectionProbe procs of package godot: `reflection_probe.are_shadows_enabled(...)` is
// `godot.reflection_probe_are_shadows_enabled(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package reflection_probe

import "../../godot"

ReflectionProbe :: godot.ReflectionProbe

are_shadows_enabled       :: godot.reflection_probe_are_shadows_enabled
get_ambient_color         :: godot.reflection_probe_get_ambient_color
get_ambient_color_energy  :: godot.reflection_probe_get_ambient_color_energy
get_ambient_mode          :: godot.reflection_probe_get_ambient_mode
get_blend_distance        :: godot.reflection_probe_get_blend_distance
get_cull_mask             :: godot.reflection_probe_get_cull_mask
get_intensity             :: godot.reflection_probe_get_intensity
get_max_distance          :: godot.reflection_probe_get_max_distance
get_mesh_lod_threshold    :: godot.reflection_probe_get_mesh_lod_threshold
get_origin_offset         :: godot.reflection_probe_get_origin_offset
get_reflection_mask       :: godot.reflection_probe_get_reflection_mask
get_size                  :: godot.reflection_probe_get_size
get_update_mode           :: godot.reflection_probe_get_update_mode
is_box_projection_enabled :: godot.reflection_probe_is_box_projection_enabled
is_set_as_interior        :: godot.reflection_probe_is_set_as_interior
set_ambient_color         :: godot.reflection_probe_set_ambient_color
set_ambient_color_energy  :: godot.reflection_probe_set_ambient_color_energy
set_ambient_mode          :: godot.reflection_probe_set_ambient_mode
set_as_interior           :: godot.reflection_probe_set_as_interior
set_blend_distance        :: godot.reflection_probe_set_blend_distance
set_cull_mask             :: godot.reflection_probe_set_cull_mask
set_enable_box_projection :: godot.reflection_probe_set_enable_box_projection
set_enable_shadows        :: godot.reflection_probe_set_enable_shadows
set_intensity             :: godot.reflection_probe_set_intensity
set_max_distance          :: godot.reflection_probe_set_max_distance
set_mesh_lod_threshold    :: godot.reflection_probe_set_mesh_lod_threshold
set_origin_offset         :: godot.reflection_probe_set_origin_offset
set_reflection_mask       :: godot.reflection_probe_set_reflection_mask
set_size                  :: godot.reflection_probe_set_size
set_update_mode           :: godot.reflection_probe_set_update_mode
