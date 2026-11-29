// Short names for the ResourcePreloader procs of package godot: `resource_preloader.add_resource(...)` is
// `godot.resource_preloader_add_resource(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package resource_preloader

import "../../godot"

ResourcePreloader :: godot.ResourcePreloader

add_resource      :: godot.resource_preloader_add_resource
get_resource      :: godot.resource_preloader_get_resource
get_resource_list :: godot.resource_preloader_get_resource_list
has_resource      :: godot.resource_preloader_has_resource
remove_resource   :: godot.resource_preloader_remove_resource
rename_resource   :: godot.resource_preloader_rename_resource
