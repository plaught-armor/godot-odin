// Short names for the EditorContextMenuPlugin procs of package godot: `editor_context_menu_plugin.add_context_menu_item(...)` is
// `godot.editor_context_menu_plugin_add_context_menu_item(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_context_menu_plugin

import "../../godot"

EditorContextMenuPlugin :: godot.EditorContextMenuPlugin

add_context_menu_item               :: godot.editor_context_menu_plugin_add_context_menu_item
add_context_menu_item_from_shortcut :: godot.editor_context_menu_plugin_add_context_menu_item_from_shortcut
add_context_submenu_item            :: godot.editor_context_menu_plugin_add_context_submenu_item
add_menu_shortcut                   :: godot.editor_context_menu_plugin_add_menu_shortcut
