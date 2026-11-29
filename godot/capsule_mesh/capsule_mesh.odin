// Short names for the CapsuleMesh procs of package godot: `capsule_mesh.get_height(...)` is
// `godot.capsule_mesh_get_height(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package capsule_mesh

import "../../godot"

CapsuleMesh :: godot.CapsuleMesh

get_height          :: godot.capsule_mesh_get_height
get_radial_segments :: godot.capsule_mesh_get_radial_segments
get_radius          :: godot.capsule_mesh_get_radius
get_rings           :: godot.capsule_mesh_get_rings
set_height          :: godot.capsule_mesh_set_height
set_radial_segments :: godot.capsule_mesh_set_radial_segments
set_radius          :: godot.capsule_mesh_set_radius
set_rings           :: godot.capsule_mesh_set_rings
