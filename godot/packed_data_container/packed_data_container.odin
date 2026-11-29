// Short names for the PackedDataContainer procs of package godot: `packed_data_container.pack(...)` is
// `godot.packed_data_container_pack(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_data_container

import "../../godot"

PackedDataContainer :: godot.PackedDataContainer

pack :: godot.packed_data_container_pack
size :: godot.packed_data_container_size
