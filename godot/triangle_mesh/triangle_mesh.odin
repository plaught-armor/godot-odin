// Short names for the TriangleMesh procs of package godot: `triangle_mesh.intersect_ray(...)` is
// `godot.triangle_mesh_intersect_ray(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package triangle_mesh

import "../../godot"

TriangleMesh :: godot.TriangleMesh

create_from_faces :: godot.triangle_mesh_create_from_faces
get_faces         :: godot.triangle_mesh_get_faces
intersect_ray     :: godot.triangle_mesh_intersect_ray
intersect_segment :: godot.triangle_mesh_intersect_segment
