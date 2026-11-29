// Short names for the Button procs of package godot: `button.get_autowrap_mode(...)` is
// `godot.button_get_autowrap_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package button

import "../../godot"

Button :: godot.Button

get_autowrap_mode           :: godot.button_get_autowrap_mode
get_autowrap_trim_flags     :: godot.button_get_autowrap_trim_flags
get_button_icon             :: godot.button_get_button_icon
get_clip_text               :: godot.button_get_clip_text
get_icon_alignment          :: godot.button_get_icon_alignment
get_language                :: godot.button_get_language
get_text                    :: godot.button_get_text
get_text_alignment          :: godot.button_get_text_alignment
get_text_direction          :: godot.button_get_text_direction
get_text_overrun_behavior   :: godot.button_get_text_overrun_behavior
get_vertical_icon_alignment :: godot.button_get_vertical_icon_alignment
is_expand_icon              :: godot.button_is_expand_icon
is_flat                     :: godot.button_is_flat
set_autowrap_mode           :: godot.button_set_autowrap_mode
set_autowrap_trim_flags     :: godot.button_set_autowrap_trim_flags
set_button_icon             :: godot.button_set_button_icon
set_clip_text               :: godot.button_set_clip_text
set_expand_icon             :: godot.button_set_expand_icon
set_flat                    :: godot.button_set_flat
set_icon_alignment          :: godot.button_set_icon_alignment
set_language                :: godot.button_set_language
set_text                    :: godot.button_set_text
set_text_alignment          :: godot.button_set_text_alignment
set_text_direction          :: godot.button_set_text_direction
set_text_overrun_behavior   :: godot.button_set_text_overrun_behavior
set_vertical_icon_alignment :: godot.button_set_vertical_icon_alignment
