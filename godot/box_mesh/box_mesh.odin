// Short names for the BoxMesh procs of package godot: `box_mesh.get_size(...)` is
// `godot.box_mesh_get_size(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package box_mesh

import "../../godot"

BoxMesh :: godot.BoxMesh

get_size             :: godot.box_mesh_get_size
get_subdivide_depth  :: godot.box_mesh_get_subdivide_depth
get_subdivide_height :: godot.box_mesh_get_subdivide_height
get_subdivide_width  :: godot.box_mesh_get_subdivide_width
set_size             :: godot.box_mesh_set_size
set_subdivide_depth  :: godot.box_mesh_set_subdivide_depth
set_subdivide_height :: godot.box_mesh_set_subdivide_height
set_subdivide_width  :: godot.box_mesh_set_subdivide_width
