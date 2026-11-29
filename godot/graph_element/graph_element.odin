// Short names for the GraphElement procs of package godot: `graph_element.get_position_offset(...)` is
// `godot.graph_element_get_position_offset(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package graph_element

import "../../godot"

GraphElement :: godot.GraphElement

get_position_offset :: godot.graph_element_get_position_offset
is_draggable        :: godot.graph_element_is_draggable
is_resizable        :: godot.graph_element_is_resizable
is_scaling_menus    :: godot.graph_element_is_scaling_menus
is_selectable       :: godot.graph_element_is_selectable
is_selected         :: godot.graph_element_is_selected
set_draggable       :: godot.graph_element_set_draggable
set_position_offset :: godot.graph_element_set_position_offset
set_resizable       :: godot.graph_element_set_resizable
set_scaling_menus   :: godot.graph_element_set_scaling_menus
set_selectable      :: godot.graph_element_set_selectable
set_selected        :: godot.graph_element_set_selected
