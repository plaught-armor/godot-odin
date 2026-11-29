// Short names for the ImmediateMesh procs of package godot: `immediate_mesh.clear_surfaces(...)` is
// `godot.immediate_mesh_clear_surfaces(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package immediate_mesh

import "../../godot"

ImmediateMesh :: godot.ImmediateMesh

clear_surfaces        :: godot.immediate_mesh_clear_surfaces
surface_add_vertex    :: godot.immediate_mesh_surface_add_vertex
surface_add_vertex_2d :: godot.immediate_mesh_surface_add_vertex_2d
surface_begin         :: godot.immediate_mesh_surface_begin
surface_end           :: godot.immediate_mesh_surface_end
surface_set_color     :: godot.immediate_mesh_surface_set_color
surface_set_normal    :: godot.immediate_mesh_surface_set_normal
surface_set_tangent   :: godot.immediate_mesh_surface_set_tangent
surface_set_uv        :: godot.immediate_mesh_surface_set_uv
surface_set_uv2       :: godot.immediate_mesh_surface_set_uv2
