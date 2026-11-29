// Short names for the OpenXRIPBinding procs of package godot: `open_xrip_binding.add_path(...)` is
// `godot.open_xrip_binding_add_path(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package open_xrip_binding

import "../../godot"

OpenXRIPBinding :: godot.OpenXRIPBinding

add_path                   :: godot.open_xrip_binding_add_path
get_action                 :: godot.open_xrip_binding_get_action
get_binding_modifier       :: godot.open_xrip_binding_get_binding_modifier
get_binding_modifier_count :: godot.open_xrip_binding_get_binding_modifier_count
get_binding_modifiers      :: godot.open_xrip_binding_get_binding_modifiers
get_binding_path           :: godot.open_xrip_binding_get_binding_path
get_path_count             :: godot.open_xrip_binding_get_path_count
get_paths                  :: godot.open_xrip_binding_get_paths
has_path                   :: godot.open_xrip_binding_has_path
remove_path                :: godot.open_xrip_binding_remove_path
set_action                 :: godot.open_xrip_binding_set_action
set_binding_modifiers      :: godot.open_xrip_binding_set_binding_modifiers
set_binding_path           :: godot.open_xrip_binding_set_binding_path
set_paths                  :: godot.open_xrip_binding_set_paths
