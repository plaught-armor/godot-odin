// Short names for the CylinderMesh procs of package godot: `cylinder_mesh.get_bottom_radius(...)` is
// `godot.cylinder_mesh_get_bottom_radius(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package cylinder_mesh

import "../../godot"

CylinderMesh :: godot.CylinderMesh

get_bottom_radius   :: godot.cylinder_mesh_get_bottom_radius
get_height          :: godot.cylinder_mesh_get_height
get_radial_segments :: godot.cylinder_mesh_get_radial_segments
get_rings           :: godot.cylinder_mesh_get_rings
get_top_radius      :: godot.cylinder_mesh_get_top_radius
is_cap_bottom       :: godot.cylinder_mesh_is_cap_bottom
is_cap_top          :: godot.cylinder_mesh_is_cap_top
set_bottom_radius   :: godot.cylinder_mesh_set_bottom_radius
set_cap_bottom      :: godot.cylinder_mesh_set_cap_bottom
set_cap_top         :: godot.cylinder_mesh_set_cap_top
set_height          :: godot.cylinder_mesh_set_height
set_radial_segments :: godot.cylinder_mesh_set_radial_segments
set_rings           :: godot.cylinder_mesh_set_rings
set_top_radius      :: godot.cylinder_mesh_set_top_radius
