// Short names for the Geometry2D procs of package godot: `geometry_2d.bresenham_line(...)` is
// `godot.geometry2d_bresenham_line(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package geometry_2d

import "../../godot"

Geometry2D :: godot.Geometry2D

singleton                             :: godot.geometry2d_singleton

bresenham_line                        :: godot.geometry2d_bresenham_line
clip_polygons                         :: godot.geometry2d_clip_polygons
clip_polyline_with_polygon            :: godot.geometry2d_clip_polyline_with_polygon
convex_hull                           :: godot.geometry2d_convex_hull
decompose_polygon_in_convex           :: godot.geometry2d_decompose_polygon_in_convex
exclude_polygons                      :: godot.geometry2d_exclude_polygons
get_closest_point_to_segment          :: godot.geometry2d_get_closest_point_to_segment
get_closest_point_to_segment_uncapped :: godot.geometry2d_get_closest_point_to_segment_uncapped
get_closest_points_between_segments   :: godot.geometry2d_get_closest_points_between_segments
intersect_polygons                    :: godot.geometry2d_intersect_polygons
intersect_polyline_with_polygon       :: godot.geometry2d_intersect_polyline_with_polygon
is_point_in_circle                    :: godot.geometry2d_is_point_in_circle
is_point_in_polygon                   :: godot.geometry2d_is_point_in_polygon
is_polygon_clockwise                  :: godot.geometry2d_is_polygon_clockwise
line_intersects_line                  :: godot.geometry2d_line_intersects_line
make_atlas                            :: godot.geometry2d_make_atlas
merge_polygons                        :: godot.geometry2d_merge_polygons
offset_polygon                        :: godot.geometry2d_offset_polygon
offset_polyline                       :: godot.geometry2d_offset_polyline
point_is_inside_triangle              :: godot.geometry2d_point_is_inside_triangle
segment_intersects_circle             :: godot.geometry2d_segment_intersects_circle
segment_intersects_segment            :: godot.geometry2d_segment_intersects_segment
triangulate_delaunay                  :: godot.geometry2d_triangulate_delaunay
triangulate_polygon                   :: godot.geometry2d_triangulate_polygon
