// Short names for the InstancePlaceholder procs of package godot: `instance_placeholder.create_instance(...)` is
// `godot.instance_placeholder_create_instance(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package instance_placeholder

import "../../godot"

InstancePlaceholder :: godot.InstancePlaceholder

create_instance   :: godot.instance_placeholder_create_instance
get_instance_path :: godot.instance_placeholder_get_instance_path
get_stored_values :: godot.instance_placeholder_get_stored_values
