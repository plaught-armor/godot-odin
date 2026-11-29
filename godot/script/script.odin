// Short names for the Script procs of package godot: `script.can_instantiate(...)` is
// `godot.script_can_instantiate(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package script

import "../../godot"

Script :: godot.Script

can_instantiate            :: godot.script_can_instantiate
get_base_script            :: godot.script_get_base_script
get_global_name            :: godot.script_get_global_name
get_instance_base_type     :: godot.script_get_instance_base_type
get_property_default_value :: godot.script_get_property_default_value
get_rpc_config             :: godot.script_get_rpc_config
get_script_constant_map    :: godot.script_get_script_constant_map
get_script_method_list     :: godot.script_get_script_method_list
get_script_property_list   :: godot.script_get_script_property_list
get_script_signal_list     :: godot.script_get_script_signal_list
get_source_code            :: godot.script_get_source_code
has_script_method          :: godot.script_has_script_method
has_script_signal          :: godot.script_has_script_signal
has_source_code            :: godot.script_has_source_code
instance_has               :: godot.script_instance_has
is_abstract                :: godot.script_is_abstract
is_tool                    :: godot.script_is_tool
reload                     :: godot.script_reload
set_source_code            :: godot.script_set_source_code
