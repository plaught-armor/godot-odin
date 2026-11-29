// Short names for the TLSOptions procs of package godot: `tls_options.client(...)` is
// `godot.tls_options_client(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tls_options

import "../../godot"

TLSOptions :: godot.TLSOptions

client                   :: godot.tls_options_client
client_unsafe            :: godot.tls_options_client_unsafe
get_common_name_override :: godot.tls_options_get_common_name_override
get_own_certificate      :: godot.tls_options_get_own_certificate
get_private_key          :: godot.tls_options_get_private_key
get_trusted_ca_chain     :: godot.tls_options_get_trusted_ca_chain
is_server                :: godot.tls_options_is_server
is_unsafe_client         :: godot.tls_options_is_unsafe_client
server                   :: godot.tls_options_server
