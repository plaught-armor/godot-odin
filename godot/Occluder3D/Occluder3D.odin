// Short names for the Occluder3D procs of package godot: `Occluder3D.get_vertices(...)` is
// `godot.occluder3d_get_vertices(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Occluder3D

import "../../godot"

Occluder3D :: godot.Occluder3D

get_indices  :: godot.occluder3d_get_indices
get_vertices :: godot.occluder3d_get_vertices
