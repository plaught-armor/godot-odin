// Short names for the InputEventMIDI procs of package godot: `input_event_midi.get_channel(...)` is
// `godot.input_event_midi_get_channel(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_event_midi

import "../../godot"

InputEventMIDI :: godot.InputEventMIDI

get_channel           :: godot.input_event_midi_get_channel
get_controller_number :: godot.input_event_midi_get_controller_number
get_controller_value  :: godot.input_event_midi_get_controller_value
get_instrument        :: godot.input_event_midi_get_instrument
get_message           :: godot.input_event_midi_get_message
get_pitch             :: godot.input_event_midi_get_pitch
get_pressure          :: godot.input_event_midi_get_pressure
get_velocity          :: godot.input_event_midi_get_velocity
set_channel           :: godot.input_event_midi_set_channel
set_controller_number :: godot.input_event_midi_set_controller_number
set_controller_value  :: godot.input_event_midi_set_controller_value
set_instrument        :: godot.input_event_midi_set_instrument
set_message           :: godot.input_event_midi_set_message
set_pitch             :: godot.input_event_midi_set_pitch
set_pressure          :: godot.input_event_midi_set_pressure
set_velocity          :: godot.input_event_midi_set_velocity
