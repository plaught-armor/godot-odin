// Short names for the ColorPickerButton procs of package godot: `color_picker_button.get_pick_color(...)` is
// `godot.color_picker_button_get_pick_color(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package color_picker_button

import "../../godot"

ColorPickerButton :: godot.ColorPickerButton

get_pick_color        :: godot.color_picker_button_get_pick_color
get_picker            :: godot.color_picker_button_get_picker
get_popup             :: godot.color_picker_button_get_popup
is_editing_alpha      :: godot.color_picker_button_is_editing_alpha
is_editing_intensity  :: godot.color_picker_button_is_editing_intensity
set_edit_alpha        :: godot.color_picker_button_set_edit_alpha
set_edit_intensity    :: godot.color_picker_button_set_edit_intensity
set_pick_color        :: godot.color_picker_button_set_pick_color
signal_color_changed  :: godot.color_picker_button_signal_color_changed
signal_picker_created :: godot.color_picker_button_signal_picker_created
signal_popup_closed   :: godot.color_picker_button_signal_popup_closed
