// Short names for the InputMap procs of package godot: `input_map.action_add_event(...)` is
// `godot.input_map_action_add_event(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package input_map

import "../../godot"

InputMap :: godot.InputMap

singleton                      :: godot.input_map_singleton

action_add_event               :: godot.input_map_action_add_event
action_erase_event             :: godot.input_map_action_erase_event
action_erase_events            :: godot.input_map_action_erase_events
action_get_deadzone            :: godot.input_map_action_get_deadzone
action_get_events              :: godot.input_map_action_get_events
action_has_event               :: godot.input_map_action_has_event
action_set_deadzone            :: godot.input_map_action_set_deadzone
add_action                     :: godot.input_map_add_action
erase_action                   :: godot.input_map_erase_action
event_is_action                :: godot.input_map_event_is_action
get_action_description         :: godot.input_map_get_action_description
get_actions                    :: godot.input_map_get_actions
has_action                     :: godot.input_map_has_action
load_from_project_settings     :: godot.input_map_load_from_project_settings
signal_project_settings_loaded :: godot.input_map_signal_project_settings_loaded
