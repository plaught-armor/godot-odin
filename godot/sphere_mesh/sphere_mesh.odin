// Short names for the SphereMesh procs of package godot: `sphere_mesh.get_height(...)` is
// `godot.sphere_mesh_get_height(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sphere_mesh

import "../../godot"

SphereMesh :: godot.SphereMesh

get_height          :: godot.sphere_mesh_get_height
get_is_hemisphere   :: godot.sphere_mesh_get_is_hemisphere
get_radial_segments :: godot.sphere_mesh_get_radial_segments
get_radius          :: godot.sphere_mesh_get_radius
get_rings           :: godot.sphere_mesh_get_rings
set_height          :: godot.sphere_mesh_set_height
set_is_hemisphere   :: godot.sphere_mesh_set_is_hemisphere
set_radial_segments :: godot.sphere_mesh_set_radial_segments
set_radius          :: godot.sphere_mesh_set_radius
set_rings           :: godot.sphere_mesh_set_rings
