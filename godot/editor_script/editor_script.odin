// Short names for the EditorScript procs of package godot: `editor_script.add_root_node(...)` is
// `godot.editor_script_add_root_node(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_script

import "../../godot"

EditorScript :: godot.EditorScript

add_root_node        :: godot.editor_script_add_root_node
get_editor_interface :: godot.editor_script_get_editor_interface
get_scene            :: godot.editor_script_get_scene
