// Short names for the UPNP procs of package godot: `upnp.add_device(...)` is
// `godot.upnp_add_device(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package upnp

import "../../godot"

UPNP :: godot.UPNP

add_device                :: godot.upnp_add_device
add_port_mapping          :: godot.upnp_add_port_mapping
clear_devices             :: godot.upnp_clear_devices
delete_port_mapping       :: godot.upnp_delete_port_mapping
discover                  :: godot.upnp_discover
get_device                :: godot.upnp_get_device
get_device_count          :: godot.upnp_get_device_count
get_discover_local_port   :: godot.upnp_get_discover_local_port
get_discover_multicast_if :: godot.upnp_get_discover_multicast_if
get_gateway               :: godot.upnp_get_gateway
is_discover_ipv6          :: godot.upnp_is_discover_ipv6
query_external_address    :: godot.upnp_query_external_address
remove_device             :: godot.upnp_remove_device
set_device                :: godot.upnp_set_device
set_discover_ipv6         :: godot.upnp_set_discover_ipv6
set_discover_local_port   :: godot.upnp_set_discover_local_port
set_discover_multicast_if :: godot.upnp_set_discover_multicast_if
