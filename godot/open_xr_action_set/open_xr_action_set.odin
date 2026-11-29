// Short names for the OpenXRActionSet procs of package godot: `open_xr_action_set.add_action(...)` is
// `godot.open_xr_action_set_add_action(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package open_xr_action_set

import "../../godot"

OpenXRActionSet :: godot.OpenXRActionSet

add_action         :: godot.open_xr_action_set_add_action
get_action_count   :: godot.open_xr_action_set_get_action_count
get_actions        :: godot.open_xr_action_set_get_actions
get_localized_name :: godot.open_xr_action_set_get_localized_name
get_priority       :: godot.open_xr_action_set_get_priority
remove_action      :: godot.open_xr_action_set_remove_action
set_actions        :: godot.open_xr_action_set_set_actions
set_localized_name :: godot.open_xr_action_set_set_localized_name
set_priority       :: godot.open_xr_action_set_set_priority
