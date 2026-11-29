// Short names for the OmniLight3D procs of package godot: `omni_light_3d.get_shadow_mode(...)` is
// `godot.omni_light3d_get_shadow_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package omni_light_3d

import "../../godot"

OmniLight3D :: godot.OmniLight3D

get_shadow_mode :: godot.omni_light3d_get_shadow_mode
set_shadow_mode :: godot.omni_light3d_set_shadow_mode
