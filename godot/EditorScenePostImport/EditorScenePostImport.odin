// Short names for the EditorScenePostImport procs of package godot: `EditorScenePostImport.get_source_file(...)` is
// `godot.editor_scene_post_import_get_source_file(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package EditorScenePostImport

import "../../godot"

EditorScenePostImport :: godot.EditorScenePostImport

get_source_file :: godot.editor_scene_post_import_get_source_file
