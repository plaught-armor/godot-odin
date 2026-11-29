// Short names for the ENetConnection procs of package godot: `e_net_connection.bandwidth_limit(...)` is
// `godot.e_net_connection_bandwidth_limit(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package e_net_connection

import "../../godot"

ENetConnection :: godot.ENetConnection

bandwidth_limit        :: godot.e_net_connection_bandwidth_limit
broadcast              :: godot.e_net_connection_broadcast
channel_limit          :: godot.e_net_connection_channel_limit
compress               :: godot.e_net_connection_compress
connect_to_host        :: godot.e_net_connection_connect_to_host
create_host            :: godot.e_net_connection_create_host
create_host_bound      :: godot.e_net_connection_create_host_bound
destroy                :: godot.e_net_connection_destroy
dtls_client_setup      :: godot.e_net_connection_dtls_client_setup
dtls_server_setup      :: godot.e_net_connection_dtls_server_setup
flush                  :: godot.e_net_connection_flush
get_local_port         :: godot.e_net_connection_get_local_port
get_max_channels       :: godot.e_net_connection_get_max_channels
get_peers              :: godot.e_net_connection_get_peers
pop_statistic          :: godot.e_net_connection_pop_statistic
refuse_new_connections :: godot.e_net_connection_refuse_new_connections
service                :: godot.e_net_connection_service
socket_send            :: godot.e_net_connection_socket_send
