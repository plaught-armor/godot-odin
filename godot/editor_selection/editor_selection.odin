// Short names for the EditorSelection procs of package godot: `editor_selection.add_node(...)` is
// `godot.editor_selection_add_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_selection

import "../../godot"

EditorSelection :: godot.EditorSelection

add_node                         :: godot.editor_selection_add_node
clear                            :: godot.editor_selection_clear
get_selected_nodes               :: godot.editor_selection_get_selected_nodes
get_top_selected_nodes           :: godot.editor_selection_get_top_selected_nodes
get_transformable_selected_nodes :: godot.editor_selection_get_transformable_selected_nodes
remove_node                      :: godot.editor_selection_remove_node
signal_selection_changed         :: godot.editor_selection_signal_selection_changed
