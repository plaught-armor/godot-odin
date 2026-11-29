// Short names for the CenterContainer procs of package godot: `center_container.is_using_top_left(...)` is
// `godot.center_container_is_using_top_left(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package center_container

import "../../godot"

CenterContainer :: godot.CenterContainer

is_using_top_left :: godot.center_container_is_using_top_left
set_use_top_left  :: godot.center_container_set_use_top_left
