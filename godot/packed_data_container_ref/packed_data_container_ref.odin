// Short names for the PackedDataContainerRef procs of package godot: `packed_data_container_ref.size(...)` is
// `godot.packed_data_container_ref_size(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_data_container_ref

import "../../godot"

PackedDataContainerRef :: godot.PackedDataContainerRef

size :: godot.packed_data_container_ref_size
