// Short names for the EditorCommandPalette procs of package godot: `editor_command_palette.add_command(...)` is
// `godot.editor_command_palette_add_command(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_command_palette

import "../../godot"

EditorCommandPalette :: godot.EditorCommandPalette

add_command    :: godot.editor_command_palette_add_command
remove_command :: godot.editor_command_palette_remove_command
