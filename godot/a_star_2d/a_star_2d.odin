// Short names for the AStar2D procs of package godot: `a_star_2d.add_point(...)` is
// `godot.a_star2d_add_point(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package a_star_2d

import "../../godot"

AStar2D :: godot.AStar2D

add_point                       :: godot.a_star2d_add_point
are_points_connected            :: godot.a_star2d_are_points_connected
clear                           :: godot.a_star2d_clear
connect_points                  :: godot.a_star2d_connect_points
disconnect_points               :: godot.a_star2d_disconnect_points
get_available_point_id          :: godot.a_star2d_get_available_point_id
get_closest_point               :: godot.a_star2d_get_closest_point
get_closest_position_in_segment :: godot.a_star2d_get_closest_position_in_segment
get_id_path                     :: godot.a_star2d_get_id_path
get_point_capacity              :: godot.a_star2d_get_point_capacity
get_point_connections           :: godot.a_star2d_get_point_connections
get_point_count                 :: godot.a_star2d_get_point_count
get_point_ids                   :: godot.a_star2d_get_point_ids
get_point_path                  :: godot.a_star2d_get_point_path
get_point_position              :: godot.a_star2d_get_point_position
get_point_weight_scale          :: godot.a_star2d_get_point_weight_scale
has_point                       :: godot.a_star2d_has_point
is_neighbor_filter_enabled      :: godot.a_star2d_is_neighbor_filter_enabled
is_point_disabled               :: godot.a_star2d_is_point_disabled
remove_point                    :: godot.a_star2d_remove_point
reserve_space                   :: godot.a_star2d_reserve_space
set_neighbor_filter_enabled     :: godot.a_star2d_set_neighbor_filter_enabled
set_point_disabled              :: godot.a_star2d_set_point_disabled
set_point_position              :: godot.a_star2d_set_point_position
set_point_weight_scale          :: godot.a_star2d_set_point_weight_scale
