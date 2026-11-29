// Short names for the TextParagraph procs of package godot: `text_paragraph.add_object(...)` is
// `godot.text_paragraph_add_object(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package text_paragraph

import "../../godot"

TextParagraph :: godot.TextParagraph

add_object                   :: godot.text_paragraph_add_object
add_string                   :: godot.text_paragraph_add_string
clear                        :: godot.text_paragraph_clear
clear_dropcap                :: godot.text_paragraph_clear_dropcap
draw                         :: godot.text_paragraph_draw
draw_dropcap                 :: godot.text_paragraph_draw_dropcap
draw_dropcap_outline         :: godot.text_paragraph_draw_dropcap_outline
draw_line                    :: godot.text_paragraph_draw_line
draw_line_outline            :: godot.text_paragraph_draw_line_outline
draw_outline                 :: godot.text_paragraph_draw_outline
duplicate                    :: godot.text_paragraph_duplicate
get_alignment                :: godot.text_paragraph_get_alignment
get_break_flags              :: godot.text_paragraph_get_break_flags
get_custom_punctuation       :: godot.text_paragraph_get_custom_punctuation
get_direction                :: godot.text_paragraph_get_direction
get_dropcap_lines            :: godot.text_paragraph_get_dropcap_lines
get_dropcap_rid              :: godot.text_paragraph_get_dropcap_rid
get_dropcap_size             :: godot.text_paragraph_get_dropcap_size
get_ellipsis_char            :: godot.text_paragraph_get_ellipsis_char
get_inferred_direction       :: godot.text_paragraph_get_inferred_direction
get_justification_flags      :: godot.text_paragraph_get_justification_flags
get_line_ascent              :: godot.text_paragraph_get_line_ascent
get_line_count               :: godot.text_paragraph_get_line_count
get_line_descent             :: godot.text_paragraph_get_line_descent
get_line_object_rect         :: godot.text_paragraph_get_line_object_rect
get_line_objects             :: godot.text_paragraph_get_line_objects
get_line_range               :: godot.text_paragraph_get_line_range
get_line_rid                 :: godot.text_paragraph_get_line_rid
get_line_size                :: godot.text_paragraph_get_line_size
get_line_spacing             :: godot.text_paragraph_get_line_spacing
get_line_underline_position  :: godot.text_paragraph_get_line_underline_position
get_line_underline_thickness :: godot.text_paragraph_get_line_underline_thickness
get_line_width               :: godot.text_paragraph_get_line_width
get_max_lines_visible        :: godot.text_paragraph_get_max_lines_visible
get_non_wrapped_size         :: godot.text_paragraph_get_non_wrapped_size
get_orientation              :: godot.text_paragraph_get_orientation
get_preserve_control         :: godot.text_paragraph_get_preserve_control
get_preserve_invalid         :: godot.text_paragraph_get_preserve_invalid
get_range                    :: godot.text_paragraph_get_range
get_rid                      :: godot.text_paragraph_get_rid
get_size                     :: godot.text_paragraph_get_size
get_text_overrun_behavior    :: godot.text_paragraph_get_text_overrun_behavior
get_width                    :: godot.text_paragraph_get_width
has_object                   :: godot.text_paragraph_has_object
hit_test                     :: godot.text_paragraph_hit_test
resize_object                :: godot.text_paragraph_resize_object
set_alignment                :: godot.text_paragraph_set_alignment
set_bidi_override            :: godot.text_paragraph_set_bidi_override
set_break_flags              :: godot.text_paragraph_set_break_flags
set_custom_punctuation       :: godot.text_paragraph_set_custom_punctuation
set_direction                :: godot.text_paragraph_set_direction
set_dropcap                  :: godot.text_paragraph_set_dropcap
set_ellipsis_char            :: godot.text_paragraph_set_ellipsis_char
set_justification_flags      :: godot.text_paragraph_set_justification_flags
set_line_spacing             :: godot.text_paragraph_set_line_spacing
set_max_lines_visible        :: godot.text_paragraph_set_max_lines_visible
set_orientation              :: godot.text_paragraph_set_orientation
set_preserve_control         :: godot.text_paragraph_set_preserve_control
set_preserve_invalid         :: godot.text_paragraph_set_preserve_invalid
set_text_overrun_behavior    :: godot.text_paragraph_set_text_overrun_behavior
set_width                    :: godot.text_paragraph_set_width
tab_align                    :: godot.text_paragraph_tab_align
