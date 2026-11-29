// Short names for the Geometry3D procs of package godot: `geometry_3d.build_box_planes(...)` is
// `godot.geometry3d_build_box_planes(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package geometry_3d

import "../../godot"

Geometry3D :: godot.Geometry3D

singleton                             :: godot.geometry3d_singleton

build_box_planes                      :: godot.geometry3d_build_box_planes
build_capsule_planes                  :: godot.geometry3d_build_capsule_planes
build_cylinder_planes                 :: godot.geometry3d_build_cylinder_planes
clip_polygon                          :: godot.geometry3d_clip_polygon
compute_convex_mesh_points            :: godot.geometry3d_compute_convex_mesh_points
get_closest_point_to_segment          :: godot.geometry3d_get_closest_point_to_segment
get_closest_point_to_segment_uncapped :: godot.geometry3d_get_closest_point_to_segment_uncapped
get_closest_points_between_segments   :: godot.geometry3d_get_closest_points_between_segments
get_triangle_barycentric_coords       :: godot.geometry3d_get_triangle_barycentric_coords
ray_intersects_triangle               :: godot.geometry3d_ray_intersects_triangle
segment_intersects_convex             :: godot.geometry3d_segment_intersects_convex
segment_intersects_cylinder           :: godot.geometry3d_segment_intersects_cylinder
segment_intersects_sphere             :: godot.geometry3d_segment_intersects_sphere
segment_intersects_triangle           :: godot.geometry3d_segment_intersects_triangle
tetrahedralize_delaunay               :: godot.geometry3d_tetrahedralize_delaunay
