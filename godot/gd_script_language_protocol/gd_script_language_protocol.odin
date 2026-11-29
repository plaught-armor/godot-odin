// Short names for the GDScriptLanguageProtocol procs of package godot: `gd_script_language_protocol.get_text_document(...)` is
// `godot.gd_script_language_protocol_get_text_document(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gd_script_language_protocol

import "../../godot"

GDScriptLanguageProtocol :: godot.GDScriptLanguageProtocol

singleton                :: godot.gd_script_language_protocol_singleton

get_text_document        :: godot.gd_script_language_protocol_get_text_document
get_workspace            :: godot.gd_script_language_protocol_get_workspace
initialize               :: godot.gd_script_language_protocol_initialize
initialized              :: godot.gd_script_language_protocol_initialized
is_initialized           :: godot.gd_script_language_protocol_is_initialized
is_smart_resolve_enabled :: godot.gd_script_language_protocol_is_smart_resolve_enabled
notify_client            :: godot.gd_script_language_protocol_notify_client
on_client_connected      :: godot.gd_script_language_protocol_on_client_connected
on_client_disconnected   :: godot.gd_script_language_protocol_on_client_disconnected
