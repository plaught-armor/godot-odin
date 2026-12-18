// Short names for the EditorSpinSlider procs of package godot: `editor_spin_slider.get_control_state(...)` is
// `godot.editor_spin_slider_get_control_state(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_spin_slider

import "../../godot"

EditorSpinSlider :: godot.EditorSpinSlider

get_control_state              :: godot.editor_spin_slider_get_control_state
get_label                      :: godot.editor_spin_slider_get_label
get_suffix                     :: godot.editor_spin_slider_get_suffix
is_deferred_drag_mode_enabled  :: godot.editor_spin_slider_is_deferred_drag_mode_enabled
is_editing_integer             :: godot.editor_spin_slider_is_editing_integer
is_flat                        :: godot.editor_spin_slider_is_flat
is_hiding_slider               :: godot.editor_spin_slider_is_hiding_slider
is_read_only                   :: godot.editor_spin_slider_is_read_only
set_control_state              :: godot.editor_spin_slider_set_control_state
set_deferred_drag_mode_enabled :: godot.editor_spin_slider_set_deferred_drag_mode_enabled
set_editing_integer            :: godot.editor_spin_slider_set_editing_integer
set_flat                       :: godot.editor_spin_slider_set_flat
set_hide_slider                :: godot.editor_spin_slider_set_hide_slider
set_label                      :: godot.editor_spin_slider_set_label
set_read_only                  :: godot.editor_spin_slider_set_read_only
set_suffix                     :: godot.editor_spin_slider_set_suffix
signal_grabbed                 :: godot.editor_spin_slider_signal_grabbed
signal_ungrabbed               :: godot.editor_spin_slider_signal_ungrabbed
signal_updown_pressed          :: godot.editor_spin_slider_signal_updown_pressed
signal_value_focus_entered     :: godot.editor_spin_slider_signal_value_focus_entered
signal_value_focus_exited      :: godot.editor_spin_slider_signal_value_focus_exited
