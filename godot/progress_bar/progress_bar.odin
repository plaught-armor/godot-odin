// Short names for the ProgressBar procs of package godot: `progress_bar.get_fill_mode(...)` is
// `godot.progress_bar_get_fill_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package progress_bar

import "../../godot"

ProgressBar :: godot.ProgressBar

get_fill_mode                           :: godot.progress_bar_get_fill_mode
is_editor_preview_indeterminate_enabled :: godot.progress_bar_is_editor_preview_indeterminate_enabled
is_indeterminate                        :: godot.progress_bar_is_indeterminate
is_percentage_shown                     :: godot.progress_bar_is_percentage_shown
set_editor_preview_indeterminate        :: godot.progress_bar_set_editor_preview_indeterminate
set_fill_mode                           :: godot.progress_bar_set_fill_mode
set_indeterminate                       :: godot.progress_bar_set_indeterminate
set_show_percentage                     :: godot.progress_bar_set_show_percentage
