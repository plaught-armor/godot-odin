// Short names for the Object procs of package godot: `Object.add_user_signal(...)` is
// `godot.object_add_user_signal(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Object

import "../../godot"

Object :: godot.Object

NOTIFICATION_POSTINITIALIZE     :: godot.Object_NOTIFICATION_POSTINITIALIZE
NOTIFICATION_PREDELETE          :: godot.Object_NOTIFICATION_PREDELETE
NOTIFICATION_EXTENSION_RELOADED :: godot.Object_NOTIFICATION_EXTENSION_RELOADED

add_user_signal              :: godot.object_add_user_signal
call                         :: godot.object_call
call_deferred                :: godot.object_call_deferred
callv                        :: godot.object_callv
can_translate_messages       :: godot.object_can_translate_messages
cancel_free                  :: godot.object_cancel_free
connect                      :: godot.object_connect
disconnect                   :: godot.object_disconnect
emit_signal                  :: godot.object_emit_signal
get                          :: godot.object_get
get_class                    :: godot.object_get_class
get_incoming_connections     :: godot.object_get_incoming_connections
get_indexed                  :: godot.object_get_indexed
get_instance_id              :: godot.object_get_instance_id
get_meta                     :: godot.object_get_meta
get_meta_list                :: godot.object_get_meta_list
get_method_argument_count    :: godot.object_get_method_argument_count
get_method_list              :: godot.object_get_method_list
get_property_list            :: godot.object_get_property_list
get_script                   :: godot.object_get_script
get_signal_connection_list   :: godot.object_get_signal_connection_list
get_signal_list              :: godot.object_get_signal_list
get_translation_domain       :: godot.object_get_translation_domain
has_connections              :: godot.object_has_connections
has_meta                     :: godot.object_has_meta
has_method                   :: godot.object_has_method
has_signal                   :: godot.object_has_signal
has_user_signal              :: godot.object_has_user_signal
is_blocking_signals          :: godot.object_is_blocking_signals
is_class                     :: godot.object_is_class
is_connected                 :: godot.object_is_connected
is_queued_for_deletion       :: godot.object_is_queued_for_deletion
notification                 :: godot.object_notification
notify_property_list_changed :: godot.object_notify_property_list_changed
property_can_revert          :: godot.object_property_can_revert
property_get_revert          :: godot.object_property_get_revert
remove_meta                  :: godot.object_remove_meta
remove_user_signal           :: godot.object_remove_user_signal
set                          :: godot.object_set
set_block_signals            :: godot.object_set_block_signals
set_deferred                 :: godot.object_set_deferred
set_indexed                  :: godot.object_set_indexed
set_message_translation      :: godot.object_set_message_translation
set_meta                     :: godot.object_set_meta
set_script                   :: godot.object_set_script
set_translation_domain       :: godot.object_set_translation_domain
signal_property_list_changed :: godot.object_signal_property_list_changed
signal_script_changed        :: godot.object_signal_script_changed
to_string                    :: godot.object_to_string
tr                           :: godot.object_tr
tr_n                         :: godot.object_tr_n
