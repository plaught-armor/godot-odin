// Short names for the ResourceLoader procs of package godot: `resource_loader.add_resource_format_loader(...)` is
// `godot.resource_loader_add_resource_format_loader(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package resource_loader

import "../../godot"

ResourceLoader :: godot.ResourceLoader

singleton                          :: godot.resource_loader_singleton

add_resource_format_loader         :: godot.resource_loader_add_resource_format_loader
exists                             :: godot.resource_loader_exists
get_cached_ref                     :: godot.resource_loader_get_cached_ref
get_dependencies                   :: godot.resource_loader_get_dependencies
get_recognized_extensions_for_type :: godot.resource_loader_get_recognized_extensions_for_type
get_resource_type                  :: godot.resource_loader_get_resource_type
get_resource_uid                   :: godot.resource_loader_get_resource_uid
has_cached                         :: godot.resource_loader_has_cached
list_directory                     :: godot.resource_loader_list_directory
load                               :: godot.resource_loader_load
load_threaded_get                  :: godot.resource_loader_load_threaded_get
load_threaded_get_status           :: godot.resource_loader_load_threaded_get_status
load_threaded_request              :: godot.resource_loader_load_threaded_request
remove_resource_format_loader      :: godot.resource_loader_remove_resource_format_loader
set_abort_on_missing_resources     :: godot.resource_loader_set_abort_on_missing_resources
