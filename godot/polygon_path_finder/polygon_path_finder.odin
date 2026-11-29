// Short names for the PolygonPathFinder procs of package godot: `polygon_path_finder.find_path(...)` is
// `godot.polygon_path_finder_find_path(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package polygon_path_finder

import "../../godot"

PolygonPathFinder :: godot.PolygonPathFinder

find_path         :: godot.polygon_path_finder_find_path
get_bounds        :: godot.polygon_path_finder_get_bounds
get_closest_point :: godot.polygon_path_finder_get_closest_point
get_intersections :: godot.polygon_path_finder_get_intersections
get_point_penalty :: godot.polygon_path_finder_get_point_penalty
is_point_inside   :: godot.polygon_path_finder_is_point_inside
set_point_penalty :: godot.polygon_path_finder_set_point_penalty
setup             :: godot.polygon_path_finder_setup
