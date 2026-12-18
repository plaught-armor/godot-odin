// Short names for the SpinBox procs of package godot: `spin_box.apply(...)` is
// `godot.spin_box_apply(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package spin_box

import "../../godot"

SpinBox :: godot.SpinBox

apply                          :: godot.spin_box_apply
get_custom_arrow_step          :: godot.spin_box_get_custom_arrow_step
get_format                     :: godot.spin_box_get_format
get_format_auto_translate_mode :: godot.spin_box_get_format_auto_translate_mode
get_horizontal_alignment       :: godot.spin_box_get_horizontal_alignment
get_line_edit                  :: godot.spin_box_get_line_edit
get_plural_format              :: godot.spin_box_get_plural_format
get_prefix                     :: godot.spin_box_get_prefix
get_suffix                     :: godot.spin_box_get_suffix
get_update_on_text_changed     :: godot.spin_box_get_update_on_text_changed
is_custom_arrow_rounding       :: godot.spin_box_is_custom_arrow_rounding
is_editable                    :: godot.spin_box_is_editable
is_select_all_on_focus         :: godot.spin_box_is_select_all_on_focus
set_custom_arrow_round         :: godot.spin_box_set_custom_arrow_round
set_custom_arrow_step          :: godot.spin_box_set_custom_arrow_step
set_editable                   :: godot.spin_box_set_editable
set_format                     :: godot.spin_box_set_format
set_format_auto_translate_mode :: godot.spin_box_set_format_auto_translate_mode
set_horizontal_alignment       :: godot.spin_box_set_horizontal_alignment
set_plural_format              :: godot.spin_box_set_plural_format
set_prefix                     :: godot.spin_box_set_prefix
set_select_all_on_focus        :: godot.spin_box_set_select_all_on_focus
set_suffix                     :: godot.spin_box_set_suffix
set_update_on_text_changed     :: godot.spin_box_set_update_on_text_changed
