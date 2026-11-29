// Short names for the Decal procs of package godot: `decal.get_albedo_mix(...)` is
// `godot.decal_get_albedo_mix(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package decal

import "../../godot"

Decal :: godot.Decal

get_albedo_mix           :: godot.decal_get_albedo_mix
get_cull_mask            :: godot.decal_get_cull_mask
get_distance_fade_begin  :: godot.decal_get_distance_fade_begin
get_distance_fade_length :: godot.decal_get_distance_fade_length
get_emission_energy      :: godot.decal_get_emission_energy
get_lower_fade           :: godot.decal_get_lower_fade
get_modulate             :: godot.decal_get_modulate
get_normal_fade          :: godot.decal_get_normal_fade
get_size                 :: godot.decal_get_size
get_texture              :: godot.decal_get_texture
get_upper_fade           :: godot.decal_get_upper_fade
is_distance_fade_enabled :: godot.decal_is_distance_fade_enabled
set_albedo_mix           :: godot.decal_set_albedo_mix
set_cull_mask            :: godot.decal_set_cull_mask
set_distance_fade_begin  :: godot.decal_set_distance_fade_begin
set_distance_fade_length :: godot.decal_set_distance_fade_length
set_emission_energy      :: godot.decal_set_emission_energy
set_enable_distance_fade :: godot.decal_set_enable_distance_fade
set_lower_fade           :: godot.decal_set_lower_fade
set_modulate             :: godot.decal_set_modulate
set_normal_fade          :: godot.decal_set_normal_fade
set_size                 :: godot.decal_set_size
set_texture              :: godot.decal_set_texture
set_upper_fade           :: godot.decal_set_upper_fade
