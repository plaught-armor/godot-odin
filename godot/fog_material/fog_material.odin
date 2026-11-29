// Short names for the FogMaterial procs of package godot: `fog_material.get_albedo(...)` is
// `godot.fog_material_get_albedo(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package fog_material

import "../../godot"

FogMaterial :: godot.FogMaterial

get_albedo          :: godot.fog_material_get_albedo
get_density         :: godot.fog_material_get_density
get_density_texture :: godot.fog_material_get_density_texture
get_edge_fade       :: godot.fog_material_get_edge_fade
get_emission        :: godot.fog_material_get_emission
get_height_falloff  :: godot.fog_material_get_height_falloff
set_albedo          :: godot.fog_material_set_albedo
set_density         :: godot.fog_material_set_density
set_density_texture :: godot.fog_material_set_density_texture
set_edge_fade       :: godot.fog_material_set_edge_fade
set_emission        :: godot.fog_material_set_emission
set_height_falloff  :: godot.fog_material_set_height_falloff
