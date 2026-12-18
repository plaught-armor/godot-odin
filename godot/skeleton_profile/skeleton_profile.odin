// Short names for the SkeletonProfile procs of package godot: `skeleton_profile.find_bone(...)` is
// `godot.skeleton_profile_find_bone(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package skeleton_profile

import "../../godot"

SkeletonProfile :: godot.SkeletonProfile

find_bone              :: godot.skeleton_profile_find_bone
get_bone_name          :: godot.skeleton_profile_get_bone_name
get_bone_parent        :: godot.skeleton_profile_get_bone_parent
get_bone_size          :: godot.skeleton_profile_get_bone_size
get_bone_tail          :: godot.skeleton_profile_get_bone_tail
get_group              :: godot.skeleton_profile_get_group
get_group_name         :: godot.skeleton_profile_get_group_name
get_group_size         :: godot.skeleton_profile_get_group_size
get_handle_offset      :: godot.skeleton_profile_get_handle_offset
get_reference_pose     :: godot.skeleton_profile_get_reference_pose
get_root_bone          :: godot.skeleton_profile_get_root_bone
get_scale_base_bone    :: godot.skeleton_profile_get_scale_base_bone
get_tail_direction     :: godot.skeleton_profile_get_tail_direction
get_texture            :: godot.skeleton_profile_get_texture
is_required            :: godot.skeleton_profile_is_required
set_bone_name          :: godot.skeleton_profile_set_bone_name
set_bone_parent        :: godot.skeleton_profile_set_bone_parent
set_bone_size          :: godot.skeleton_profile_set_bone_size
set_bone_tail          :: godot.skeleton_profile_set_bone_tail
set_group              :: godot.skeleton_profile_set_group
set_group_name         :: godot.skeleton_profile_set_group_name
set_group_size         :: godot.skeleton_profile_set_group_size
set_handle_offset      :: godot.skeleton_profile_set_handle_offset
set_reference_pose     :: godot.skeleton_profile_set_reference_pose
set_required           :: godot.skeleton_profile_set_required
set_root_bone          :: godot.skeleton_profile_set_root_bone
set_scale_base_bone    :: godot.skeleton_profile_set_scale_base_bone
set_tail_direction     :: godot.skeleton_profile_set_tail_direction
set_texture            :: godot.skeleton_profile_set_texture
signal_profile_updated :: godot.skeleton_profile_signal_profile_updated
