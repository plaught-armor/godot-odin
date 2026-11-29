// Short names for the MissingResource procs of package godot: `missing_resource.get_original_class(...)` is
// `godot.missing_resource_get_original_class(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package missing_resource

import "../../godot"

MissingResource :: godot.MissingResource

get_original_class       :: godot.missing_resource_get_original_class
is_recording_properties  :: godot.missing_resource_is_recording_properties
set_original_class       :: godot.missing_resource_set_original_class
set_recording_properties :: godot.missing_resource_set_recording_properties
