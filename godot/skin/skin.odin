// Short names for the Skin procs of package godot: `skin.add_bind(...)` is
// `godot.skin_add_bind(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package skin

import "../../godot"

Skin :: godot.Skin

add_bind       :: godot.skin_add_bind
add_named_bind :: godot.skin_add_named_bind
clear_binds    :: godot.skin_clear_binds
get_bind_bone  :: godot.skin_get_bind_bone
get_bind_count :: godot.skin_get_bind_count
get_bind_name  :: godot.skin_get_bind_name
get_bind_pose  :: godot.skin_get_bind_pose
set_bind_bone  :: godot.skin_set_bind_bone
set_bind_count :: godot.skin_set_bind_count
set_bind_name  :: godot.skin_set_bind_name
set_bind_pose  :: godot.skin_set_bind_pose
