// Short names for the EditorInspectorPlugin procs of package godot: `editor_inspector_plugin.add_custom_control(...)` is
// `godot.editor_inspector_plugin_add_custom_control(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_inspector_plugin

import "../../godot"

EditorInspectorPlugin :: godot.EditorInspectorPlugin

add_custom_control                          :: godot.editor_inspector_plugin_add_custom_control
add_property_editor                         :: godot.editor_inspector_plugin_add_property_editor
add_property_editor_for_multiple_properties :: godot.editor_inspector_plugin_add_property_editor_for_multiple_properties
