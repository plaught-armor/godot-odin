// Short names for the Skeleton2D procs of package godot: `skeleton_2d.execute_modifications(...)` is
// `godot.skeleton2d_execute_modifications(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package skeleton_2d

import "../../godot"

Skeleton2D :: godot.Skeleton2D

execute_modifications        :: godot.skeleton2d_execute_modifications
get_bone                     :: godot.skeleton2d_get_bone
get_bone_count               :: godot.skeleton2d_get_bone_count
get_bone_local_pose_override :: godot.skeleton2d_get_bone_local_pose_override
get_modification_stack       :: godot.skeleton2d_get_modification_stack
get_skeleton                 :: godot.skeleton2d_get_skeleton
set_bone_local_pose_override :: godot.skeleton2d_set_bone_local_pose_override
set_modification_stack       :: godot.skeleton2d_set_modification_stack
signal_bone_setup_changed    :: godot.skeleton2d_signal_bone_setup_changed
