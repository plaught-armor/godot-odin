// Short names for the BackBufferCopy procs of package godot: `back_buffer_copy.get_copy_mode(...)` is
// `godot.back_buffer_copy_get_copy_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package back_buffer_copy

import "../../godot"

BackBufferCopy :: godot.BackBufferCopy

get_copy_mode :: godot.back_buffer_copy_get_copy_mode
get_rect      :: godot.back_buffer_copy_get_rect
set_copy_mode :: godot.back_buffer_copy_set_copy_mode
set_rect      :: godot.back_buffer_copy_set_rect
