// Short names for the UPNPDevice procs of package godot: `upnp_device.add_port_mapping(...)` is
// `godot.upnp_device_add_port_mapping(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package upnp_device

import "../../godot"

UPNPDevice :: godot.UPNPDevice

add_port_mapping       :: godot.upnp_device_add_port_mapping
delete_port_mapping    :: godot.upnp_device_delete_port_mapping
get_description_url    :: godot.upnp_device_get_description_url
get_igd_control_url    :: godot.upnp_device_get_igd_control_url
get_igd_our_addr       :: godot.upnp_device_get_igd_our_addr
get_igd_service_type   :: godot.upnp_device_get_igd_service_type
get_igd_status         :: godot.upnp_device_get_igd_status
get_service_type       :: godot.upnp_device_get_service_type
is_valid_gateway       :: godot.upnp_device_is_valid_gateway
query_external_address :: godot.upnp_device_query_external_address
set_description_url    :: godot.upnp_device_set_description_url
set_igd_control_url    :: godot.upnp_device_set_igd_control_url
set_igd_our_addr       :: godot.upnp_device_set_igd_our_addr
set_igd_service_type   :: godot.upnp_device_set_igd_service_type
set_igd_status         :: godot.upnp_device_set_igd_status
set_service_type       :: godot.upnp_device_set_service_type
