// Short names for the EditorScenePostImportPlugin procs of package godot: `editor_scene_post_import_plugin.add_import_option(...)` is
// `godot.editor_scene_post_import_plugin_add_import_option(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_scene_post_import_plugin

import "../../godot"

EditorScenePostImportPlugin :: godot.EditorScenePostImportPlugin

add_import_option          :: godot.editor_scene_post_import_plugin_add_import_option
add_import_option_advanced :: godot.editor_scene_post_import_plugin_add_import_option_advanced
get_option_value           :: godot.editor_scene_post_import_plugin_get_option_value
