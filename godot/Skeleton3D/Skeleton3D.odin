// Short names for the Skeleton3D procs of package godot: `Skeleton3D.get_bone_pose(...)` is
// `godot.skeleton3d_get_bone_pose(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Skeleton3D

import "../../godot"

Skeleton3D :: godot.Skeleton3D

NOTIFICATION_UPDATE_SKELETON :: godot.Skeleton3D_NOTIFICATION_UPDATE_SKELETON

add_bone                                  :: godot.skeleton3d_add_bone
advance                                   :: godot.skeleton3d_advance
clear_bones                               :: godot.skeleton3d_clear_bones
clear_bones_global_pose_override          :: godot.skeleton3d_clear_bones_global_pose_override
create_skin_from_rest_transforms          :: godot.skeleton3d_create_skin_from_rest_transforms
find_bone                                 :: godot.skeleton3d_find_bone
force_update_all_bone_transforms          :: godot.skeleton3d_force_update_all_bone_transforms
force_update_bone_child_transform         :: godot.skeleton3d_force_update_bone_child_transform
get_animate_physical_bones                :: godot.skeleton3d_get_animate_physical_bones
get_bone_children                         :: godot.skeleton3d_get_bone_children
get_bone_count                            :: godot.skeleton3d_get_bone_count
get_bone_global_pose                      :: godot.skeleton3d_get_bone_global_pose
get_bone_global_pose_no_override          :: godot.skeleton3d_get_bone_global_pose_no_override
get_bone_global_pose_override             :: godot.skeleton3d_get_bone_global_pose_override
get_bone_global_rest                      :: godot.skeleton3d_get_bone_global_rest
get_bone_meta                             :: godot.skeleton3d_get_bone_meta
get_bone_meta_list                        :: godot.skeleton3d_get_bone_meta_list
get_bone_name                             :: godot.skeleton3d_get_bone_name
get_bone_parent                           :: godot.skeleton3d_get_bone_parent
get_bone_pose                             :: godot.skeleton3d_get_bone_pose
get_bone_pose_position                    :: godot.skeleton3d_get_bone_pose_position
get_bone_pose_rotation                    :: godot.skeleton3d_get_bone_pose_rotation
get_bone_pose_scale                       :: godot.skeleton3d_get_bone_pose_scale
get_bone_rest                             :: godot.skeleton3d_get_bone_rest
get_bone_skin_scale                       :: godot.skeleton3d_get_bone_skin_scale
get_concatenated_bone_names               :: godot.skeleton3d_get_concatenated_bone_names
get_modifier_callback_mode_process        :: godot.skeleton3d_get_modifier_callback_mode_process
get_motion_scale                          :: godot.skeleton3d_get_motion_scale
get_parentless_bones                      :: godot.skeleton3d_get_parentless_bones
get_version                               :: godot.skeleton3d_get_version
has_bone_meta                             :: godot.skeleton3d_has_bone_meta
is_bone_enabled                           :: godot.skeleton3d_is_bone_enabled
is_show_rest_only                         :: godot.skeleton3d_is_show_rest_only
localize_rests                            :: godot.skeleton3d_localize_rests
physical_bones_add_collision_exception    :: godot.skeleton3d_physical_bones_add_collision_exception
physical_bones_remove_collision_exception :: godot.skeleton3d_physical_bones_remove_collision_exception
physical_bones_start_simulation           :: godot.skeleton3d_physical_bones_start_simulation
physical_bones_stop_simulation            :: godot.skeleton3d_physical_bones_stop_simulation
register_skin                             :: godot.skeleton3d_register_skin
reset_bone_pose                           :: godot.skeleton3d_reset_bone_pose
reset_bone_poses                          :: godot.skeleton3d_reset_bone_poses
set_animate_physical_bones                :: godot.skeleton3d_set_animate_physical_bones
set_bone_enabled                          :: godot.skeleton3d_set_bone_enabled
set_bone_global_pose                      :: godot.skeleton3d_set_bone_global_pose
set_bone_global_pose_override             :: godot.skeleton3d_set_bone_global_pose_override
set_bone_meta                             :: godot.skeleton3d_set_bone_meta
set_bone_name                             :: godot.skeleton3d_set_bone_name
set_bone_parent                           :: godot.skeleton3d_set_bone_parent
set_bone_pose                             :: godot.skeleton3d_set_bone_pose
set_bone_pose_position                    :: godot.skeleton3d_set_bone_pose_position
set_bone_pose_rotation                    :: godot.skeleton3d_set_bone_pose_rotation
set_bone_pose_scale                       :: godot.skeleton3d_set_bone_pose_scale
set_bone_rest                             :: godot.skeleton3d_set_bone_rest
set_bone_skin_scale                       :: godot.skeleton3d_set_bone_skin_scale
set_modifier_callback_mode_process        :: godot.skeleton3d_set_modifier_callback_mode_process
set_motion_scale                          :: godot.skeleton3d_set_motion_scale
set_show_rest_only                        :: godot.skeleton3d_set_show_rest_only
signal_bone_enabled_changed               :: godot.skeleton3d_signal_bone_enabled_changed
signal_bone_list_changed                  :: godot.skeleton3d_signal_bone_list_changed
signal_pose_updated                       :: godot.skeleton3d_signal_pose_updated
signal_rest_updated                       :: godot.skeleton3d_signal_rest_updated
signal_show_rest_only_changed             :: godot.skeleton3d_signal_show_rest_only_changed
signal_skeleton_updated                   :: godot.skeleton3d_signal_skeleton_updated
unparent_bone_and_rest                    :: godot.skeleton3d_unparent_bone_and_rest
