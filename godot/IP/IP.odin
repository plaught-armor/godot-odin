// Short names for the IP procs of package godot: `IP.clear_cache(...)` is
// `godot.ip_clear_cache(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package IP

import "../../godot"

IP :: godot.IP

RESOLVER_MAX_QUERIES :: godot.IP_RESOLVER_MAX_QUERIES
RESOLVER_INVALID_ID  :: godot.IP_RESOLVER_INVALID_ID

singleton                   :: godot.ip_singleton

clear_cache                 :: godot.ip_clear_cache
erase_resolve_item          :: godot.ip_erase_resolve_item
get_local_addresses         :: godot.ip_get_local_addresses
get_local_interfaces        :: godot.ip_get_local_interfaces
get_resolve_item_address    :: godot.ip_get_resolve_item_address
get_resolve_item_addresses  :: godot.ip_get_resolve_item_addresses
get_resolve_item_status     :: godot.ip_get_resolve_item_status
resolve_hostname            :: godot.ip_resolve_hostname
resolve_hostname_addresses  :: godot.ip_resolve_hostname_addresses
resolve_hostname_queue_item :: godot.ip_resolve_hostname_queue_item
