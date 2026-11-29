// Short names for the Bone2D procs of package godot: `bone_2d.apply_rest(...)` is
// `godot.bone2d_apply_rest(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package bone_2d

import "../../godot"

Bone2D :: godot.Bone2D

apply_rest                         :: godot.bone2d_apply_rest
get_autocalculate_length_and_angle :: godot.bone2d_get_autocalculate_length_and_angle
get_bone_angle                     :: godot.bone2d_get_bone_angle
get_index_in_skeleton              :: godot.bone2d_get_index_in_skeleton
get_length                         :: godot.bone2d_get_length
get_rest                           :: godot.bone2d_get_rest
get_skeleton_rest                  :: godot.bone2d_get_skeleton_rest
set_autocalculate_length_and_angle :: godot.bone2d_set_autocalculate_length_and_angle
set_bone_angle                     :: godot.bone2d_set_bone_angle
set_length                         :: godot.bone2d_set_length
set_rest                           :: godot.bone2d_set_rest
