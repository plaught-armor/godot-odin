// Short names for the Performance procs of package godot: `performance.add_custom_monitor(...)` is
// `godot.performance_add_custom_monitor(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package performance

import "../../godot"

Performance :: godot.Performance

singleton                     :: godot.performance_singleton

add_custom_monitor            :: godot.performance_add_custom_monitor
get_custom_monitor            :: godot.performance_get_custom_monitor
get_custom_monitor_names      :: godot.performance_get_custom_monitor_names
get_custom_monitor_types      :: godot.performance_get_custom_monitor_types
get_monitor                   :: godot.performance_get_monitor
get_monitor_modification_time :: godot.performance_get_monitor_modification_time
has_custom_monitor            :: godot.performance_has_custom_monitor
remove_custom_monitor         :: godot.performance_remove_custom_monitor
