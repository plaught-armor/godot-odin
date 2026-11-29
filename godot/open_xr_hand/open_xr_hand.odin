// Short names for the OpenXRHand procs of package godot: `open_xr_hand.get_bone_update(...)` is
// `godot.open_xr_hand_get_bone_update(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package open_xr_hand

import "../../godot"

OpenXRHand :: godot.OpenXRHand

get_bone_update   :: godot.open_xr_hand_get_bone_update
get_hand          :: godot.open_xr_hand_get_hand
get_hand_skeleton :: godot.open_xr_hand_get_hand_skeleton
get_motion_range  :: godot.open_xr_hand_get_motion_range
get_skeleton_rig  :: godot.open_xr_hand_get_skeleton_rig
set_bone_update   :: godot.open_xr_hand_set_bone_update
set_hand          :: godot.open_xr_hand_set_hand
set_hand_skeleton :: godot.open_xr_hand_set_hand_skeleton
set_motion_range  :: godot.open_xr_hand_set_motion_range
set_skeleton_rig  :: godot.open_xr_hand_set_skeleton_rig
