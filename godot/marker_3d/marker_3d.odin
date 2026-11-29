// Short names for the Marker3D procs of package godot: `marker_3d.get_gizmo_extents(...)` is
// `godot.marker3d_get_gizmo_extents(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package marker_3d

import "../../godot"

Marker3D :: godot.Marker3D

get_gizmo_extents :: godot.marker3d_get_gizmo_extents
set_gizmo_extents :: godot.marker3d_set_gizmo_extents
