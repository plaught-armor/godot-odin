// Short names for the PlaneMesh procs of package godot: `plane_mesh.get_center_offset(...)` is
// `godot.plane_mesh_get_center_offset(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package plane_mesh

import "../../godot"

PlaneMesh :: godot.PlaneMesh

get_center_offset   :: godot.plane_mesh_get_center_offset
get_orientation     :: godot.plane_mesh_get_orientation
get_size            :: godot.plane_mesh_get_size
get_subdivide_depth :: godot.plane_mesh_get_subdivide_depth
get_subdivide_width :: godot.plane_mesh_get_subdivide_width
set_center_offset   :: godot.plane_mesh_set_center_offset
set_orientation     :: godot.plane_mesh_set_orientation
set_size            :: godot.plane_mesh_set_size
set_subdivide_depth :: godot.plane_mesh_set_subdivide_depth
set_subdivide_width :: godot.plane_mesh_set_subdivide_width
