// Short names for the Polygon2D procs of package godot: `polygon_2d.add_bone(...)` is
// `godot.polygon2d_add_bone(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package polygon_2d

import "../../godot"

Polygon2D :: godot.Polygon2D

add_bone                  :: godot.polygon2d_add_bone
clear_bones               :: godot.polygon2d_clear_bones
erase_bone                :: godot.polygon2d_erase_bone
get_antialiased           :: godot.polygon2d_get_antialiased
get_bone_count            :: godot.polygon2d_get_bone_count
get_bone_path             :: godot.polygon2d_get_bone_path
get_bone_weights          :: godot.polygon2d_get_bone_weights
get_color                 :: godot.polygon2d_get_color
get_internal_vertex_count :: godot.polygon2d_get_internal_vertex_count
get_invert_border         :: godot.polygon2d_get_invert_border
get_invert_enabled        :: godot.polygon2d_get_invert_enabled
get_offset                :: godot.polygon2d_get_offset
get_polygon               :: godot.polygon2d_get_polygon
get_polygons              :: godot.polygon2d_get_polygons
get_skeleton              :: godot.polygon2d_get_skeleton
get_texture               :: godot.polygon2d_get_texture
get_texture_offset        :: godot.polygon2d_get_texture_offset
get_texture_rotation      :: godot.polygon2d_get_texture_rotation
get_texture_scale         :: godot.polygon2d_get_texture_scale
get_uv                    :: godot.polygon2d_get_uv
get_vertex_colors         :: godot.polygon2d_get_vertex_colors
set_antialiased           :: godot.polygon2d_set_antialiased
set_bone_path             :: godot.polygon2d_set_bone_path
set_bone_weights          :: godot.polygon2d_set_bone_weights
set_color                 :: godot.polygon2d_set_color
set_internal_vertex_count :: godot.polygon2d_set_internal_vertex_count
set_invert_border         :: godot.polygon2d_set_invert_border
set_invert_enabled        :: godot.polygon2d_set_invert_enabled
set_offset                :: godot.polygon2d_set_offset
set_polygon               :: godot.polygon2d_set_polygon
set_polygons              :: godot.polygon2d_set_polygons
set_skeleton              :: godot.polygon2d_set_skeleton
set_texture               :: godot.polygon2d_set_texture
set_texture_offset        :: godot.polygon2d_set_texture_offset
set_texture_rotation      :: godot.polygon2d_set_texture_rotation
set_texture_scale         :: godot.polygon2d_set_texture_scale
set_uv                    :: godot.polygon2d_set_uv
set_vertex_colors         :: godot.polygon2d_set_vertex_colors
