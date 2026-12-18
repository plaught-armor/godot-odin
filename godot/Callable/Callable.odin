// Short names for the Callable procs of package godot: `Callable.is_valid(...)` is
// `godot.callable_is_valid(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Callable

import "../../godot"

Callable :: godot.Callable

// The constructors, picked by the argument types: (), (Callable) or (object, method: StringName).
new                         :: godot.callable_new

bind                        :: godot.callable_bind
bindv                       :: godot.callable_bindv
call                        :: godot.callable_call
call_deferred               :: godot.callable_call_deferred
callv                       :: godot.callable_callv
create                      :: godot.callable_create
data                        :: godot.callable_data
destroy                     :: godot.callable_destroy
get_argument_count          :: godot.callable_get_argument_count
get_bound_arguments         :: godot.callable_get_bound_arguments
get_bound_arguments_count   :: godot.callable_get_bound_arguments_count
get_method                  :: godot.callable_get_method
get_object                  :: godot.callable_get_object
get_object_id               :: godot.callable_get_object_id
get_unbound_arguments_count :: godot.callable_get_unbound_arguments_count
hash                        :: godot.callable_hash
is_custom                   :: godot.callable_is_custom
is_null                     :: godot.callable_is_null
is_standard                 :: godot.callable_is_standard
is_valid                    :: godot.callable_is_valid
odin_self                   :: godot.callable_odin_self
rpc                         :: godot.callable_rpc
rpc_id                      :: godot.callable_rpc_id
unbind                      :: godot.callable_unbind
