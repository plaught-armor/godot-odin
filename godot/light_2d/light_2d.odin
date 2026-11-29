// Short names for the Light2D procs of package godot: `light_2d.get_blend_mode(...)` is
// `godot.light2d_get_blend_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package light_2d

import "../../godot"

Light2D :: godot.Light2D

get_blend_mode            :: godot.light2d_get_blend_mode
get_color                 :: godot.light2d_get_color
get_energy                :: godot.light2d_get_energy
get_height                :: godot.light2d_get_height
get_item_cull_mask        :: godot.light2d_get_item_cull_mask
get_item_shadow_cull_mask :: godot.light2d_get_item_shadow_cull_mask
get_layer_range_max       :: godot.light2d_get_layer_range_max
get_layer_range_min       :: godot.light2d_get_layer_range_min
get_shadow_color          :: godot.light2d_get_shadow_color
get_shadow_filter         :: godot.light2d_get_shadow_filter
get_shadow_smooth         :: godot.light2d_get_shadow_smooth
get_z_range_max           :: godot.light2d_get_z_range_max
get_z_range_min           :: godot.light2d_get_z_range_min
is_editor_only            :: godot.light2d_is_editor_only
is_enabled                :: godot.light2d_is_enabled
is_shadow_enabled         :: godot.light2d_is_shadow_enabled
set_blend_mode            :: godot.light2d_set_blend_mode
set_color                 :: godot.light2d_set_color
set_editor_only           :: godot.light2d_set_editor_only
set_enabled               :: godot.light2d_set_enabled
set_energy                :: godot.light2d_set_energy
set_height                :: godot.light2d_set_height
set_item_cull_mask        :: godot.light2d_set_item_cull_mask
set_item_shadow_cull_mask :: godot.light2d_set_item_shadow_cull_mask
set_layer_range_max       :: godot.light2d_set_layer_range_max
set_layer_range_min       :: godot.light2d_set_layer_range_min
set_shadow_color          :: godot.light2d_set_shadow_color
set_shadow_enabled        :: godot.light2d_set_shadow_enabled
set_shadow_filter         :: godot.light2d_set_shadow_filter
set_shadow_smooth         :: godot.light2d_set_shadow_smooth
set_z_range_max           :: godot.light2d_set_z_range_max
set_z_range_min           :: godot.light2d_set_z_range_min
