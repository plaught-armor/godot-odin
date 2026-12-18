// Short names for the SceneTreeTimer procs of package godot: `scene_tree_timer.get_time_left(...)` is
// `godot.scene_tree_timer_get_time_left(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scene_tree_timer

import "../../godot"

SceneTreeTimer :: godot.SceneTreeTimer

get_time_left  :: godot.scene_tree_timer_get_time_left
set_time_left  :: godot.scene_tree_timer_set_time_left
signal_timeout :: godot.scene_tree_timer_signal_timeout
