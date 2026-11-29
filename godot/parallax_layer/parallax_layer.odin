// Short names for the ParallaxLayer procs of package godot: `parallax_layer.get_mirroring(...)` is
// `godot.parallax_layer_get_mirroring(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package parallax_layer

import "../../godot"

ParallaxLayer :: godot.ParallaxLayer

get_mirroring     :: godot.parallax_layer_get_mirroring
get_motion_offset :: godot.parallax_layer_get_motion_offset
get_motion_scale  :: godot.parallax_layer_get_motion_scale
set_mirroring     :: godot.parallax_layer_set_mirroring
set_motion_offset :: godot.parallax_layer_set_motion_offset
set_motion_scale  :: godot.parallax_layer_set_motion_scale
