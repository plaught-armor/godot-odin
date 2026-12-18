// Short names for the CollisionObject2D procs of package godot: `collision_object_2d.create_shape_owner(...)` is
// `godot.collision_object2d_create_shape_owner(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package collision_object_2d

import "../../godot"

CollisionObject2D :: godot.CollisionObject2D

create_shape_owner                          :: godot.collision_object2d_create_shape_owner
get_collision_layer                         :: godot.collision_object2d_get_collision_layer
get_collision_layer_value                   :: godot.collision_object2d_get_collision_layer_value
get_collision_mask                          :: godot.collision_object2d_get_collision_mask
get_collision_mask_value                    :: godot.collision_object2d_get_collision_mask_value
get_collision_priority                      :: godot.collision_object2d_get_collision_priority
get_disable_mode                            :: godot.collision_object2d_get_disable_mode
get_rid                                     :: godot.collision_object2d_get_rid
get_shape_owner_one_way_collision_direction :: godot.collision_object2d_get_shape_owner_one_way_collision_direction
get_shape_owner_one_way_collision_margin    :: godot.collision_object2d_get_shape_owner_one_way_collision_margin
get_shape_owners                            :: godot.collision_object2d_get_shape_owners
is_pickable                                 :: godot.collision_object2d_is_pickable
is_shape_owner_disabled                     :: godot.collision_object2d_is_shape_owner_disabled
is_shape_owner_one_way_collision_enabled    :: godot.collision_object2d_is_shape_owner_one_way_collision_enabled
remove_shape_owner                          :: godot.collision_object2d_remove_shape_owner
set_collision_layer                         :: godot.collision_object2d_set_collision_layer
set_collision_layer_value                   :: godot.collision_object2d_set_collision_layer_value
set_collision_mask                          :: godot.collision_object2d_set_collision_mask
set_collision_mask_value                    :: godot.collision_object2d_set_collision_mask_value
set_collision_priority                      :: godot.collision_object2d_set_collision_priority
set_disable_mode                            :: godot.collision_object2d_set_disable_mode
set_pickable                                :: godot.collision_object2d_set_pickable
shape_find_owner                            :: godot.collision_object2d_shape_find_owner
shape_owner_add_shape                       :: godot.collision_object2d_shape_owner_add_shape
shape_owner_clear_shapes                    :: godot.collision_object2d_shape_owner_clear_shapes
shape_owner_get_owner                       :: godot.collision_object2d_shape_owner_get_owner
shape_owner_get_shape                       :: godot.collision_object2d_shape_owner_get_shape
shape_owner_get_shape_count                 :: godot.collision_object2d_shape_owner_get_shape_count
shape_owner_get_shape_index                 :: godot.collision_object2d_shape_owner_get_shape_index
shape_owner_get_transform                   :: godot.collision_object2d_shape_owner_get_transform
shape_owner_remove_shape                    :: godot.collision_object2d_shape_owner_remove_shape
shape_owner_set_disabled                    :: godot.collision_object2d_shape_owner_set_disabled
shape_owner_set_one_way_collision           :: godot.collision_object2d_shape_owner_set_one_way_collision
shape_owner_set_one_way_collision_direction :: godot.collision_object2d_shape_owner_set_one_way_collision_direction
shape_owner_set_one_way_collision_margin    :: godot.collision_object2d_shape_owner_set_one_way_collision_margin
shape_owner_set_transform                   :: godot.collision_object2d_shape_owner_set_transform
signal_input_event                          :: godot.collision_object2d_signal_input_event
signal_mouse_entered                        :: godot.collision_object2d_signal_mouse_entered
signal_mouse_exited                         :: godot.collision_object2d_signal_mouse_exited
signal_mouse_shape_entered                  :: godot.collision_object2d_signal_mouse_shape_entered
signal_mouse_shape_exited                   :: godot.collision_object2d_signal_mouse_shape_exited
