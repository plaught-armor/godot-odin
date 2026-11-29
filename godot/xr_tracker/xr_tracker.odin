// Short names for the XRTracker procs of package godot: `xr_tracker.get_tracker_desc(...)` is
// `godot.xr_tracker_get_tracker_desc(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_tracker

import "../../godot"

XRTracker :: godot.XRTracker

get_tracker_desc :: godot.xr_tracker_get_tracker_desc
get_tracker_name :: godot.xr_tracker_get_tracker_name
get_tracker_type :: godot.xr_tracker_get_tracker_type
set_tracker_desc :: godot.xr_tracker_set_tracker_desc
set_tracker_name :: godot.xr_tracker_set_tracker_name
set_tracker_type :: godot.xr_tracker_set_tracker_type
