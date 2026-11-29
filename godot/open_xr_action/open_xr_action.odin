// Short names for the OpenXRAction procs of package godot: `open_xr_action.get_action_type(...)` is
// `godot.open_xr_action_get_action_type(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package open_xr_action

import "../../godot"

OpenXRAction :: godot.OpenXRAction

get_action_type    :: godot.open_xr_action_get_action_type
get_localized_name :: godot.open_xr_action_get_localized_name
get_toplevel_paths :: godot.open_xr_action_get_toplevel_paths
set_action_type    :: godot.open_xr_action_set_action_type
set_localized_name :: godot.open_xr_action_set_localized_name
set_toplevel_paths :: godot.open_xr_action_set_toplevel_paths
