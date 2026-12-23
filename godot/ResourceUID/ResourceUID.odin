// Short names for the ResourceUID procs of package godot: `ResourceUID.add_id(...)` is
// `godot.resource_uid_add_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ResourceUID

import "../../godot"

ResourceUID :: godot.ResourceUID

INVALID_ID :: godot.ResourceUID_INVALID_ID

singleton          :: godot.resource_uid_singleton

add_id             :: godot.resource_uid_add_id
create_id          :: godot.resource_uid_create_id
create_id_for_path :: godot.resource_uid_create_id_for_path
ensure_path        :: godot.resource_uid_ensure_path
get_id_path        :: godot.resource_uid_get_id_path
has_id             :: godot.resource_uid_has_id
id_to_text         :: godot.resource_uid_id_to_text
path_to_uid        :: godot.resource_uid_path_to_uid
remove_id          :: godot.resource_uid_remove_id
set_id             :: godot.resource_uid_set_id
text_to_id         :: godot.resource_uid_text_to_id
uid_to_path        :: godot.resource_uid_uid_to_path
