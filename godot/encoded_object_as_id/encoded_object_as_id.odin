// Short names for the EncodedObjectAsID procs of package godot: `encoded_object_as_id.get_object_id(...)` is
// `godot.encoded_object_as_id_get_object_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package encoded_object_as_id

import "../../godot"

EncodedObjectAsID :: godot.EncodedObjectAsID

get_object_id :: godot.encoded_object_as_id_get_object_id
set_object_id :: godot.encoded_object_as_id_set_object_id
