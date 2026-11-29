// Short names for the Sky procs of package godot: `sky.get_material(...)` is
// `godot.sky_get_material(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package sky

import "../../godot"

Sky :: godot.Sky

get_material      :: godot.sky_get_material
get_process_mode  :: godot.sky_get_process_mode
get_radiance_size :: godot.sky_get_radiance_size
set_material      :: godot.sky_set_material
set_process_mode  :: godot.sky_set_process_mode
set_radiance_size :: godot.sky_set_radiance_size
