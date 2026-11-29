// Short names for the DirectionalLight3D procs of package godot: `directional_light_3d.get_shadow_mode(...)` is
// `godot.directional_light3d_get_shadow_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package directional_light_3d

import "../../godot"

DirectionalLight3D :: godot.DirectionalLight3D

get_shadow_mode         :: godot.directional_light3d_get_shadow_mode
get_sky_mode            :: godot.directional_light3d_get_sky_mode
is_blend_splits_enabled :: godot.directional_light3d_is_blend_splits_enabled
set_blend_splits        :: godot.directional_light3d_set_blend_splits
set_shadow_mode         :: godot.directional_light3d_set_shadow_mode
set_sky_mode            :: godot.directional_light3d_set_sky_mode
