// Short names for the CompositorEffect procs of package godot: `compositor_effect.get_access_resolved_color(...)` is
// `godot.compositor_effect_get_access_resolved_color(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package compositor_effect

import "../../godot"

CompositorEffect :: godot.CompositorEffect

get_access_resolved_color   :: godot.compositor_effect_get_access_resolved_color
get_access_resolved_depth   :: godot.compositor_effect_get_access_resolved_depth
get_effect_callback_type    :: godot.compositor_effect_get_effect_callback_type
get_enabled                 :: godot.compositor_effect_get_enabled
get_needs_motion_vectors    :: godot.compositor_effect_get_needs_motion_vectors
get_needs_normal_roughness  :: godot.compositor_effect_get_needs_normal_roughness
get_needs_separate_specular :: godot.compositor_effect_get_needs_separate_specular
set_access_resolved_color   :: godot.compositor_effect_set_access_resolved_color
set_access_resolved_depth   :: godot.compositor_effect_set_access_resolved_depth
set_effect_callback_type    :: godot.compositor_effect_set_effect_callback_type
set_enabled                 :: godot.compositor_effect_set_enabled
set_needs_motion_vectors    :: godot.compositor_effect_set_needs_motion_vectors
set_needs_normal_roughness  :: godot.compositor_effect_set_needs_normal_roughness
set_needs_separate_specular :: godot.compositor_effect_set_needs_separate_specular
