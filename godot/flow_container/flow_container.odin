// Short names for the FlowContainer procs of package godot: `flow_container.get_alignment(...)` is
// `godot.flow_container_get_alignment(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package flow_container

import "../../godot"

FlowContainer :: godot.FlowContainer

get_alignment           :: godot.flow_container_get_alignment
get_last_wrap_alignment :: godot.flow_container_get_last_wrap_alignment
get_line_count          :: godot.flow_container_get_line_count
is_reverse_fill         :: godot.flow_container_is_reverse_fill
is_vertical             :: godot.flow_container_is_vertical
set_alignment           :: godot.flow_container_set_alignment
set_last_wrap_alignment :: godot.flow_container_set_last_wrap_alignment
set_reverse_fill        :: godot.flow_container_set_reverse_fill
set_vertical            :: godot.flow_container_set_vertical
