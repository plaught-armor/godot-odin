// Short names for the LightmapGIData procs of package godot: `lightmap_gi_data.add_user(...)` is
// `godot.lightmap_gi_data_add_user(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package lightmap_gi_data

import "../../godot"

LightmapGIData :: godot.LightmapGIData

add_user                     :: godot.lightmap_gi_data_add_user
clear_users                  :: godot.lightmap_gi_data_clear_users
get_light_texture            :: godot.lightmap_gi_data_get_light_texture
get_lightmap_textures        :: godot.lightmap_gi_data_get_lightmap_textures
get_shadowmask_textures      :: godot.lightmap_gi_data_get_shadowmask_textures
get_user_count               :: godot.lightmap_gi_data_get_user_count
get_user_path                :: godot.lightmap_gi_data_get_user_path
is_using_spherical_harmonics :: godot.lightmap_gi_data_is_using_spherical_harmonics
set_light_texture            :: godot.lightmap_gi_data_set_light_texture
set_lightmap_textures        :: godot.lightmap_gi_data_set_lightmap_textures
set_shadowmask_textures      :: godot.lightmap_gi_data_set_shadowmask_textures
set_uses_spherical_harmonics :: godot.lightmap_gi_data_set_uses_spherical_harmonics
