// Short names for the JavaScriptBridge procs of package godot: `java_script_bridge.create_callback(...)` is
// `godot.java_script_bridge_create_callback(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package java_script_bridge

import "../../godot"

JavaScriptBridge :: godot.JavaScriptBridge

singleton                      :: godot.java_script_bridge_singleton

create_callback                :: godot.java_script_bridge_create_callback
create_object                  :: godot.java_script_bridge_create_object
download_buffer                :: godot.java_script_bridge_download_buffer
eval                           :: godot.java_script_bridge_eval
force_fs_sync                  :: godot.java_script_bridge_force_fs_sync
get_interface                  :: godot.java_script_bridge_get_interface
is_js_buffer                   :: godot.java_script_bridge_is_js_buffer
js_buffer_to_packed_byte_array :: godot.java_script_bridge_js_buffer_to_packed_byte_array
pwa_needs_update               :: godot.java_script_bridge_pwa_needs_update
pwa_update                     :: godot.java_script_bridge_pwa_update
signal_pwa_update_available    :: godot.java_script_bridge_signal_pwa_update_available
