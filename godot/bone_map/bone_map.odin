// Short names for the BoneMap procs of package godot: `bone_map.find_profile_bone_name(...)` is
// `godot.bone_map_find_profile_bone_name(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package bone_map

import "../../godot"

BoneMap :: godot.BoneMap

find_profile_bone_name  :: godot.bone_map_find_profile_bone_name
get_profile             :: godot.bone_map_get_profile
get_skeleton_bone_name  :: godot.bone_map_get_skeleton_bone_name
set_profile             :: godot.bone_map_set_profile
set_skeleton_bone_name  :: godot.bone_map_set_skeleton_bone_name
signal_bone_map_updated :: godot.bone_map_signal_bone_map_updated
signal_profile_updated  :: godot.bone_map_signal_profile_updated
