// Short names for the SurfaceTool procs of package godot: `SurfaceTool.add_index(...)` is
// `godot.surface_tool_add_index(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package SurfaceTool

import "../../godot"

SurfaceTool :: godot.SurfaceTool

add_index                  :: godot.surface_tool_add_index
add_triangle_fan           :: godot.surface_tool_add_triangle_fan
add_vertex                 :: godot.surface_tool_add_vertex
append_from                :: godot.surface_tool_append_from
begin                      :: godot.surface_tool_begin
clear                      :: godot.surface_tool_clear
commit                     :: godot.surface_tool_commit
commit_to_arrays           :: godot.surface_tool_commit_to_arrays
create_from                :: godot.surface_tool_create_from
create_from_arrays         :: godot.surface_tool_create_from_arrays
create_from_blend_shape    :: godot.surface_tool_create_from_blend_shape
deindex                    :: godot.surface_tool_deindex
generate_lod               :: godot.surface_tool_generate_lod
generate_normals           :: godot.surface_tool_generate_normals
generate_tangents          :: godot.surface_tool_generate_tangents
get_aabb                   :: godot.surface_tool_get_aabb
get_custom_format          :: godot.surface_tool_get_custom_format
get_index_count            :: godot.surface_tool_get_index_count
get_primitive_type         :: godot.surface_tool_get_primitive_type
get_skin_weight_count      :: godot.surface_tool_get_skin_weight_count
get_vertex_count           :: godot.surface_tool_get_vertex_count
index                      :: godot.surface_tool_index
optimize_indices_for_cache :: godot.surface_tool_optimize_indices_for_cache
set_bones                  :: godot.surface_tool_set_bones
set_color                  :: godot.surface_tool_set_color
set_custom                 :: godot.surface_tool_set_custom
set_custom_format          :: godot.surface_tool_set_custom_format
set_material               :: godot.surface_tool_set_material
set_normal                 :: godot.surface_tool_set_normal
set_skin_weight_count      :: godot.surface_tool_set_skin_weight_count
set_smooth_group           :: godot.surface_tool_set_smooth_group
set_tangent                :: godot.surface_tool_set_tangent
set_uv                     :: godot.surface_tool_set_uv
set_uv2                    :: godot.surface_tool_set_uv2
set_weights                :: godot.surface_tool_set_weights
