// Short names for the ResourceSaver procs of package godot: `resource_saver.add_resource_format_saver(...)` is
// `godot.resource_saver_add_resource_format_saver(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package resource_saver

import "../../godot"

ResourceSaver :: godot.ResourceSaver

singleton                    :: godot.resource_saver_singleton

add_resource_format_saver    :: godot.resource_saver_add_resource_format_saver
get_recognized_extensions    :: godot.resource_saver_get_recognized_extensions
get_resource_id_for_path     :: godot.resource_saver_get_resource_id_for_path
remove_resource_format_saver :: godot.resource_saver_remove_resource_format_saver
save                         :: godot.resource_saver_save
set_uid                      :: godot.resource_saver_set_uid
