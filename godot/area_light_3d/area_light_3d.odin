// Short names for the AreaLight3D procs of package godot: `area_light_3d.get_area_size(...)` is
// `godot.area_light3d_get_area_size(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package area_light_3d

import "../../godot"

AreaLight3D :: godot.AreaLight3D

get_area_size              :: godot.area_light3d_get_area_size
get_area_texture           :: godot.area_light3d_get_area_texture
is_area_normalizing_energy :: godot.area_light3d_is_area_normalizing_energy
set_area_normalize_energy  :: godot.area_light3d_set_area_normalize_energy
set_area_size              :: godot.area_light3d_set_area_size
set_area_texture           :: godot.area_light3d_set_area_texture
