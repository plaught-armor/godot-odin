// Short names for the MissingNode procs of package godot: `missing_node.get_original_class(...)` is
// `godot.missing_node_get_original_class(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package missing_node

import "../../godot"

MissingNode :: godot.MissingNode

get_original_class       :: godot.missing_node_get_original_class
get_original_scene       :: godot.missing_node_get_original_scene
is_recording_properties  :: godot.missing_node_is_recording_properties
is_recording_signals     :: godot.missing_node_is_recording_signals
set_original_class       :: godot.missing_node_set_original_class
set_original_scene       :: godot.missing_node_set_original_scene
set_recording_properties :: godot.missing_node_set_recording_properties
set_recording_signals    :: godot.missing_node_set_recording_signals
