// Short names for the Node3D procs of package godot: `Node3D.get_global_transform(...)` is
// `godot.node3d_get_global_transform(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Node3D

import "../../godot"

Node3D :: godot.Node3D

NOTIFICATION_TRANSFORM_CHANGED       :: godot.Node3D_NOTIFICATION_TRANSFORM_CHANGED
NOTIFICATION_ENTER_WORLD             :: godot.Node3D_NOTIFICATION_ENTER_WORLD
NOTIFICATION_EXIT_WORLD              :: godot.Node3D_NOTIFICATION_EXIT_WORLD
NOTIFICATION_VISIBILITY_CHANGED      :: godot.Node3D_NOTIFICATION_VISIBILITY_CHANGED
NOTIFICATION_LOCAL_TRANSFORM_CHANGED :: godot.Node3D_NOTIFICATION_LOCAL_TRANSFORM_CHANGED

add_gizmo                               :: godot.node3d_add_gizmo
clear_gizmos                            :: godot.node3d_clear_gizmos
clear_subgizmo_selection                :: godot.node3d_clear_subgizmo_selection
force_update_transform                  :: godot.node3d_force_update_transform
get_basis                               :: godot.node3d_get_basis
get_gizmos                              :: godot.node3d_get_gizmos
get_global_basis                        :: godot.node3d_get_global_basis
get_global_position                     :: godot.node3d_get_global_position
get_global_rotation                     :: godot.node3d_get_global_rotation
get_global_rotation_degrees             :: godot.node3d_get_global_rotation_degrees
get_global_transform                    :: godot.node3d_get_global_transform
get_global_transform_interpolated       :: godot.node3d_get_global_transform_interpolated
get_parent_node_3d                      :: godot.node3d_get_parent_node_3d
get_position                            :: godot.node3d_get_position
get_quaternion                          :: godot.node3d_get_quaternion
get_rotation                            :: godot.node3d_get_rotation
get_rotation_degrees                    :: godot.node3d_get_rotation_degrees
get_rotation_edit_mode                  :: godot.node3d_get_rotation_edit_mode
get_rotation_order                      :: godot.node3d_get_rotation_order
get_scale                               :: godot.node3d_get_scale
get_transform                           :: godot.node3d_get_transform
get_visibility_parent                   :: godot.node3d_get_visibility_parent
get_world_3d                            :: godot.node3d_get_world_3d
global_rotate                           :: godot.node3d_global_rotate
global_scale                            :: godot.node3d_global_scale
global_translate                        :: godot.node3d_global_translate
hide                                    :: godot.node3d_hide
is_local_transform_notification_enabled :: godot.node3d_is_local_transform_notification_enabled
is_scale_disabled                       :: godot.node3d_is_scale_disabled
is_set_as_top_level                     :: godot.node3d_is_set_as_top_level
is_transform_notification_enabled       :: godot.node3d_is_transform_notification_enabled
is_visible                              :: godot.node3d_is_visible
is_visible_in_tree                      :: godot.node3d_is_visible_in_tree
look_at                                 :: godot.node3d_look_at
look_at_from_position                   :: godot.node3d_look_at_from_position
orthonormalize                          :: godot.node3d_orthonormalize
rotate                                  :: godot.node3d_rotate
rotate_object_local                     :: godot.node3d_rotate_object_local
rotate_x                                :: godot.node3d_rotate_x
rotate_y                                :: godot.node3d_rotate_y
rotate_z                                :: godot.node3d_rotate_z
scale_object_local                      :: godot.node3d_scale_object_local
set_as_top_level                        :: godot.node3d_set_as_top_level
set_basis                               :: godot.node3d_set_basis
set_disable_scale                       :: godot.node3d_set_disable_scale
set_global_basis                        :: godot.node3d_set_global_basis
set_global_position                     :: godot.node3d_set_global_position
set_global_rotation                     :: godot.node3d_set_global_rotation
set_global_rotation_degrees             :: godot.node3d_set_global_rotation_degrees
set_global_transform                    :: godot.node3d_set_global_transform
set_identity                            :: godot.node3d_set_identity
set_ignore_transform_notification       :: godot.node3d_set_ignore_transform_notification
set_notify_local_transform              :: godot.node3d_set_notify_local_transform
set_notify_transform                    :: godot.node3d_set_notify_transform
set_position                            :: godot.node3d_set_position
set_quaternion                          :: godot.node3d_set_quaternion
set_rotation                            :: godot.node3d_set_rotation
set_rotation_degrees                    :: godot.node3d_set_rotation_degrees
set_rotation_edit_mode                  :: godot.node3d_set_rotation_edit_mode
set_rotation_order                      :: godot.node3d_set_rotation_order
set_scale                               :: godot.node3d_set_scale
set_subgizmo_selection                  :: godot.node3d_set_subgizmo_selection
set_transform                           :: godot.node3d_set_transform
set_visibility_parent                   :: godot.node3d_set_visibility_parent
set_visible                             :: godot.node3d_set_visible
show                                    :: godot.node3d_show
signal_visibility_changed               :: godot.node3d_signal_visibility_changed
to_global                               :: godot.node3d_to_global
to_local                                :: godot.node3d_to_local
translate                               :: godot.node3d_translate
translate_object_local                  :: godot.node3d_translate_object_local
update_gizmos                           :: godot.node3d_update_gizmos
