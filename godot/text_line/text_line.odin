// Short names for the TextLine procs of package godot: `text_line.add_object(...)` is
// `godot.text_line_add_object(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package text_line

import "../../godot"

TextLine :: godot.TextLine

add_object                   :: godot.text_line_add_object
add_string                   :: godot.text_line_add_string
clear                        :: godot.text_line_clear
draw                         :: godot.text_line_draw
draw_outline                 :: godot.text_line_draw_outline
duplicate                    :: godot.text_line_duplicate
get_direction                :: godot.text_line_get_direction
get_ellipsis_char            :: godot.text_line_get_ellipsis_char
get_flags                    :: godot.text_line_get_flags
get_horizontal_alignment     :: godot.text_line_get_horizontal_alignment
get_inferred_direction       :: godot.text_line_get_inferred_direction
get_line_ascent              :: godot.text_line_get_line_ascent
get_line_descent             :: godot.text_line_get_line_descent
get_line_underline_position  :: godot.text_line_get_line_underline_position
get_line_underline_thickness :: godot.text_line_get_line_underline_thickness
get_line_width               :: godot.text_line_get_line_width
get_object_rect              :: godot.text_line_get_object_rect
get_objects                  :: godot.text_line_get_objects
get_orientation              :: godot.text_line_get_orientation
get_preserve_control         :: godot.text_line_get_preserve_control
get_preserve_invalid         :: godot.text_line_get_preserve_invalid
get_rid                      :: godot.text_line_get_rid
get_size                     :: godot.text_line_get_size
get_text_overrun_behavior    :: godot.text_line_get_text_overrun_behavior
get_width                    :: godot.text_line_get_width
has_object                   :: godot.text_line_has_object
hit_test                     :: godot.text_line_hit_test
resize_object                :: godot.text_line_resize_object
set_bidi_override            :: godot.text_line_set_bidi_override
set_direction                :: godot.text_line_set_direction
set_ellipsis_char            :: godot.text_line_set_ellipsis_char
set_flags                    :: godot.text_line_set_flags
set_horizontal_alignment     :: godot.text_line_set_horizontal_alignment
set_orientation              :: godot.text_line_set_orientation
set_preserve_control         :: godot.text_line_set_preserve_control
set_preserve_invalid         :: godot.text_line_set_preserve_invalid
set_text_overrun_behavior    :: godot.text_line_set_text_overrun_behavior
set_width                    :: godot.text_line_set_width
tab_align                    :: godot.text_line_tab_align
