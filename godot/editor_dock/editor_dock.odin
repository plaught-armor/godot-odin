// Short names for the EditorDock procs of package godot: `editor_dock.close(...)` is
// `godot.editor_dock_close(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_dock

import "../../godot"

EditorDock :: godot.EditorDock

close                   :: godot.editor_dock_close
get_available_layouts   :: godot.editor_dock_get_available_layouts
get_default_slot        :: godot.editor_dock_get_default_slot
get_dock_icon           :: godot.editor_dock_get_dock_icon
get_dock_shortcut       :: godot.editor_dock_get_dock_shortcut
get_force_show_icon     :: godot.editor_dock_get_force_show_icon
get_icon_name           :: godot.editor_dock_get_icon_name
get_layout_key          :: godot.editor_dock_get_layout_key
get_title               :: godot.editor_dock_get_title
get_title_color         :: godot.editor_dock_get_title_color
is_allow_switch_screen  :: godot.editor_dock_is_allow_switch_screen
is_closable             :: godot.editor_dock_is_closable
is_global               :: godot.editor_dock_is_global
is_transient            :: godot.editor_dock_is_transient
make_visible            :: godot.editor_dock_make_visible
open                    :: godot.editor_dock_open
set_allow_switch_screen :: godot.editor_dock_set_allow_switch_screen
set_available_layouts   :: godot.editor_dock_set_available_layouts
set_closable            :: godot.editor_dock_set_closable
set_default_slot        :: godot.editor_dock_set_default_slot
set_dock_icon           :: godot.editor_dock_set_dock_icon
set_dock_shortcut       :: godot.editor_dock_set_dock_shortcut
set_force_show_icon     :: godot.editor_dock_set_force_show_icon
set_global              :: godot.editor_dock_set_global
set_icon_name           :: godot.editor_dock_set_icon_name
set_layout_key          :: godot.editor_dock_set_layout_key
set_title               :: godot.editor_dock_set_title
set_title_color         :: godot.editor_dock_set_title_color
set_transient           :: godot.editor_dock_set_transient
signal_closed           :: godot.editor_dock_signal_closed
signal_opened           :: godot.editor_dock_signal_opened
