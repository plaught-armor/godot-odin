// Short names for the ThemeDB procs of package godot: `theme_db.get_default_theme(...)` is
// `godot.theme_db_get_default_theme(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package theme_db

import "../../godot"

ThemeDB :: godot.ThemeDB

singleton               :: godot.theme_db_singleton

get_default_theme       :: godot.theme_db_get_default_theme
get_fallback_base_scale :: godot.theme_db_get_fallback_base_scale
get_fallback_font       :: godot.theme_db_get_fallback_font
get_fallback_font_size  :: godot.theme_db_get_fallback_font_size
get_fallback_icon       :: godot.theme_db_get_fallback_icon
get_fallback_sound      :: godot.theme_db_get_fallback_sound
get_fallback_stylebox   :: godot.theme_db_get_fallback_stylebox
get_project_theme       :: godot.theme_db_get_project_theme
set_fallback_base_scale :: godot.theme_db_set_fallback_base_scale
set_fallback_font       :: godot.theme_db_set_fallback_font
set_fallback_font_size  :: godot.theme_db_set_fallback_font_size
set_fallback_icon       :: godot.theme_db_set_fallback_icon
set_fallback_sound      :: godot.theme_db_set_fallback_sound
set_fallback_stylebox   :: godot.theme_db_set_fallback_stylebox
signal_fallback_changed :: godot.theme_db_signal_fallback_changed
