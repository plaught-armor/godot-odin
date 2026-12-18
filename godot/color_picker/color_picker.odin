// Short names for the ColorPicker procs of package godot: `color_picker.add_preset(...)` is
// `godot.color_picker_add_preset(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package color_picker

import "../../godot"

ColorPicker :: godot.ColorPicker

add_preset            :: godot.color_picker_add_preset
add_recent_preset     :: godot.color_picker_add_recent_preset
are_modes_visible     :: godot.color_picker_are_modes_visible
are_presets_visible   :: godot.color_picker_are_presets_visible
are_sliders_visible   :: godot.color_picker_are_sliders_visible
are_swatches_enabled  :: godot.color_picker_are_swatches_enabled
erase_preset          :: godot.color_picker_erase_preset
erase_recent_preset   :: godot.color_picker_erase_recent_preset
get_color_mode        :: godot.color_picker_get_color_mode
get_pick_color        :: godot.color_picker_get_pick_color
get_picker_shape      :: godot.color_picker_get_picker_shape
get_presets           :: godot.color_picker_get_presets
get_recent_presets    :: godot.color_picker_get_recent_presets
is_deferred_mode      :: godot.color_picker_is_deferred_mode
is_editing_alpha      :: godot.color_picker_is_editing_alpha
is_editing_intensity  :: godot.color_picker_is_editing_intensity
is_hex_visible        :: godot.color_picker_is_hex_visible
is_sampler_visible    :: godot.color_picker_is_sampler_visible
set_can_add_swatches  :: godot.color_picker_set_can_add_swatches
set_color_mode        :: godot.color_picker_set_color_mode
set_deferred_mode     :: godot.color_picker_set_deferred_mode
set_edit_alpha        :: godot.color_picker_set_edit_alpha
set_edit_intensity    :: godot.color_picker_set_edit_intensity
set_hex_visible       :: godot.color_picker_set_hex_visible
set_modes_visible     :: godot.color_picker_set_modes_visible
set_pick_color        :: godot.color_picker_set_pick_color
set_picker_shape      :: godot.color_picker_set_picker_shape
set_presets_visible   :: godot.color_picker_set_presets_visible
set_sampler_visible   :: godot.color_picker_set_sampler_visible
set_sliders_visible   :: godot.color_picker_set_sliders_visible
signal_color_changed  :: godot.color_picker_signal_color_changed
signal_preset_added   :: godot.color_picker_signal_preset_added
signal_preset_removed :: godot.color_picker_signal_preset_removed
