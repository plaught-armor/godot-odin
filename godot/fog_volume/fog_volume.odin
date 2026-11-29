// Short names for the FogVolume procs of package godot: `fog_volume.set_shape(...)` is
// `godot.fog_volume_set_shape(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package fog_volume

import "../../godot"

FogVolume :: godot.FogVolume

get_material :: godot.fog_volume_get_material
get_shape    :: godot.fog_volume_get_shape
get_size     :: godot.fog_volume_get_size
set_material :: godot.fog_volume_set_material
set_shape    :: godot.fog_volume_set_shape
set_size     :: godot.fog_volume_set_size
