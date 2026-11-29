// Short names for the AnimationNodeSync procs of package godot: `animation_node_sync.is_using_sync(...)` is
// `godot.animation_node_sync_is_using_sync(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_node_sync

import "../../godot"

AnimationNodeSync :: godot.AnimationNodeSync

is_using_sync :: godot.animation_node_sync_is_using_sync
set_use_sync  :: godot.animation_node_sync_set_use_sync
