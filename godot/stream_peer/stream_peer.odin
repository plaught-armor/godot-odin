// Short names for the StreamPeer procs of package godot: `stream_peer.get_16(...)` is
// `godot.stream_peer_get_16(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package stream_peer

import "../../godot"

StreamPeer :: godot.StreamPeer

get_16                :: godot.stream_peer_get_16
get_32                :: godot.stream_peer_get_32
get_64                :: godot.stream_peer_get_64
get_8                 :: godot.stream_peer_get_8
get_available_bytes   :: godot.stream_peer_get_available_bytes
get_data              :: godot.stream_peer_get_data
get_double            :: godot.stream_peer_get_double
get_float             :: godot.stream_peer_get_float
get_half              :: godot.stream_peer_get_half
get_partial_data      :: godot.stream_peer_get_partial_data
get_string            :: godot.stream_peer_get_string
get_u16               :: godot.stream_peer_get_u16
get_u32               :: godot.stream_peer_get_u32
get_u64               :: godot.stream_peer_get_u64
get_u8                :: godot.stream_peer_get_u8
get_utf8_string       :: godot.stream_peer_get_utf8_string
get_var               :: godot.stream_peer_get_var
is_big_endian_enabled :: godot.stream_peer_is_big_endian_enabled
put_16                :: godot.stream_peer_put_16
put_32                :: godot.stream_peer_put_32
put_64                :: godot.stream_peer_put_64
put_8                 :: godot.stream_peer_put_8
put_data              :: godot.stream_peer_put_data
put_double            :: godot.stream_peer_put_double
put_float             :: godot.stream_peer_put_float
put_half              :: godot.stream_peer_put_half
put_partial_data      :: godot.stream_peer_put_partial_data
put_string            :: godot.stream_peer_put_string
put_u16               :: godot.stream_peer_put_u16
put_u32               :: godot.stream_peer_put_u32
put_u64               :: godot.stream_peer_put_u64
put_u8                :: godot.stream_peer_put_u8
put_utf8_string       :: godot.stream_peer_put_utf8_string
put_var               :: godot.stream_peer_put_var
set_big_endian        :: godot.stream_peer_set_big_endian
