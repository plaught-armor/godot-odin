// Short names for the AnimationNodeExtension procs of package godot: `animation_node_extension.get_remaining_time(...)` is
// `godot.animation_node_extension_get_remaining_time(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_node_extension

import "../../godot"

AnimationNodeExtension :: godot.AnimationNodeExtension

get_remaining_time :: godot.animation_node_extension_get_remaining_time
is_looping         :: godot.animation_node_extension_is_looping
