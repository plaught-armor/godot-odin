// Short names for the TorusMesh procs of package godot: `torus_mesh.get_inner_radius(...)` is
// `godot.torus_mesh_get_inner_radius(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package torus_mesh

import "../../godot"

TorusMesh :: godot.TorusMesh

get_inner_radius  :: godot.torus_mesh_get_inner_radius
get_outer_radius  :: godot.torus_mesh_get_outer_radius
get_ring_segments :: godot.torus_mesh_get_ring_segments
get_rings         :: godot.torus_mesh_get_rings
set_inner_radius  :: godot.torus_mesh_set_inner_radius
set_outer_radius  :: godot.torus_mesh_set_outer_radius
set_ring_segments :: godot.torus_mesh_set_ring_segments
set_rings         :: godot.torus_mesh_set_rings
