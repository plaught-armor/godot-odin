// Short names for the VisualInstance3D procs of package godot: `visual_instance_3d.get_aabb(...)` is
// `godot.visual_instance3d_get_aabb(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package visual_instance_3d

import "../../godot"

VisualInstance3D :: godot.VisualInstance3D

get_aabb                    :: godot.visual_instance3d_get_aabb
get_base                    :: godot.visual_instance3d_get_base
get_instance                :: godot.visual_instance3d_get_instance
get_layer_mask              :: godot.visual_instance3d_get_layer_mask
get_layer_mask_value        :: godot.visual_instance3d_get_layer_mask_value
get_sorting_offset          :: godot.visual_instance3d_get_sorting_offset
is_sorting_use_aabb_center  :: godot.visual_instance3d_is_sorting_use_aabb_center
set_base                    :: godot.visual_instance3d_set_base
set_layer_mask              :: godot.visual_instance3d_set_layer_mask
set_layer_mask_value        :: godot.visual_instance3d_set_layer_mask_value
set_sorting_offset          :: godot.visual_instance3d_set_sorting_offset
set_sorting_use_aabb_center :: godot.visual_instance3d_set_sorting_use_aabb_center
