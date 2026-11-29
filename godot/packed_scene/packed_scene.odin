// Short names for the PackedScene procs of package godot: `packed_scene.can_instantiate(...)` is
// `godot.packed_scene_can_instantiate(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_scene

import "../../godot"

PackedScene :: godot.PackedScene

can_instantiate :: godot.packed_scene_can_instantiate
get_state       :: godot.packed_scene_get_state
instantiate     :: godot.packed_scene_instantiate
pack            :: godot.packed_scene_pack
