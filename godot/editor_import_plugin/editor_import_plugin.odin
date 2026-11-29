// Short names for the EditorImportPlugin procs of package godot: `editor_import_plugin.append_import_external_resource(...)` is
// `godot.editor_import_plugin_append_import_external_resource(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_import_plugin

import "../../godot"

EditorImportPlugin :: godot.EditorImportPlugin

append_import_external_resource :: godot.editor_import_plugin_append_import_external_resource
