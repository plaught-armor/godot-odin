// Short names for the LightmapGI procs of package godot: `lightmap_gi.get_bake_quality(...)` is
// `godot.lightmap_gi_get_bake_quality(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package lightmap_gi

import "../../godot"

LightmapGI :: godot.LightmapGI

get_bake_quality              :: godot.lightmap_gi_get_bake_quality
get_bias                      :: godot.lightmap_gi_get_bias
get_bounce_indirect_energy    :: godot.lightmap_gi_get_bounce_indirect_energy
get_bounces                   :: godot.lightmap_gi_get_bounces
get_camera_attributes         :: godot.lightmap_gi_get_camera_attributes
get_denoiser_range            :: godot.lightmap_gi_get_denoiser_range
get_denoiser_strength         :: godot.lightmap_gi_get_denoiser_strength
get_environment_custom_color  :: godot.lightmap_gi_get_environment_custom_color
get_environment_custom_energy :: godot.lightmap_gi_get_environment_custom_energy
get_environment_custom_sky    :: godot.lightmap_gi_get_environment_custom_sky
get_environment_mode          :: godot.lightmap_gi_get_environment_mode
get_generate_probes           :: godot.lightmap_gi_get_generate_probes
get_light_data                :: godot.lightmap_gi_get_light_data
get_max_texture_size          :: godot.lightmap_gi_get_max_texture_size
get_shadowmask_mode           :: godot.lightmap_gi_get_shadowmask_mode
get_specular_intensity        :: godot.lightmap_gi_get_specular_intensity
get_supersampling_factor      :: godot.lightmap_gi_get_supersampling_factor
get_texel_scale               :: godot.lightmap_gi_get_texel_scale
is_directional                :: godot.lightmap_gi_is_directional
is_interior                   :: godot.lightmap_gi_is_interior
is_supersampling_enabled      :: godot.lightmap_gi_is_supersampling_enabled
is_using_denoiser             :: godot.lightmap_gi_is_using_denoiser
is_using_texture_for_bounces  :: godot.lightmap_gi_is_using_texture_for_bounces
set_bake_quality              :: godot.lightmap_gi_set_bake_quality
set_bias                      :: godot.lightmap_gi_set_bias
set_bounce_indirect_energy    :: godot.lightmap_gi_set_bounce_indirect_energy
set_bounces                   :: godot.lightmap_gi_set_bounces
set_camera_attributes         :: godot.lightmap_gi_set_camera_attributes
set_denoiser_range            :: godot.lightmap_gi_set_denoiser_range
set_denoiser_strength         :: godot.lightmap_gi_set_denoiser_strength
set_directional               :: godot.lightmap_gi_set_directional
set_environment_custom_color  :: godot.lightmap_gi_set_environment_custom_color
set_environment_custom_energy :: godot.lightmap_gi_set_environment_custom_energy
set_environment_custom_sky    :: godot.lightmap_gi_set_environment_custom_sky
set_environment_mode          :: godot.lightmap_gi_set_environment_mode
set_generate_probes           :: godot.lightmap_gi_set_generate_probes
set_interior                  :: godot.lightmap_gi_set_interior
set_light_data                :: godot.lightmap_gi_set_light_data
set_max_texture_size          :: godot.lightmap_gi_set_max_texture_size
set_shadowmask_mode           :: godot.lightmap_gi_set_shadowmask_mode
set_specular_intensity        :: godot.lightmap_gi_set_specular_intensity
set_supersampling_enabled     :: godot.lightmap_gi_set_supersampling_enabled
set_supersampling_factor      :: godot.lightmap_gi_set_supersampling_factor
set_texel_scale               :: godot.lightmap_gi_set_texel_scale
set_use_denoiser              :: godot.lightmap_gi_set_use_denoiser
set_use_texture_for_bounces   :: godot.lightmap_gi_set_use_texture_for_bounces
