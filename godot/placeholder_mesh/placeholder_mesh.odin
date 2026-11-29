// Short names for the PlaceholderMesh procs of package godot: `placeholder_mesh.set_aabb(...)` is
// `godot.placeholder_mesh_set_aabb(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package placeholder_mesh

import "../../godot"

PlaceholderMesh :: godot.PlaceholderMesh

set_aabb :: godot.placeholder_mesh_set_aabb
