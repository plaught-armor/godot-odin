// Short names for the Light3D procs of package godot: `light_3d.get_allow_contact_shadows(...)` is
// `godot.light3d_get_allow_contact_shadows(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package light_3d

import "../../godot"

Light3D :: godot.Light3D

get_allow_contact_shadows    :: godot.light3d_get_allow_contact_shadows
get_bake_mode                :: godot.light3d_get_bake_mode
get_color                    :: godot.light3d_get_color
get_correlated_color         :: godot.light3d_get_correlated_color
get_cull_mask                :: godot.light3d_get_cull_mask
get_distance_fade_begin      :: godot.light3d_get_distance_fade_begin
get_distance_fade_length     :: godot.light3d_get_distance_fade_length
get_distance_fade_shadow     :: godot.light3d_get_distance_fade_shadow
get_param                    :: godot.light3d_get_param
get_projector                :: godot.light3d_get_projector
get_shadow_caster_mask       :: godot.light3d_get_shadow_caster_mask
get_shadow_reverse_cull_face :: godot.light3d_get_shadow_reverse_cull_face
get_temperature              :: godot.light3d_get_temperature
has_shadow                   :: godot.light3d_has_shadow
is_distance_fade_enabled     :: godot.light3d_is_distance_fade_enabled
is_editor_only               :: godot.light3d_is_editor_only
is_negative                  :: godot.light3d_is_negative
set_allow_contact_shadows    :: godot.light3d_set_allow_contact_shadows
set_bake_mode                :: godot.light3d_set_bake_mode
set_color                    :: godot.light3d_set_color
set_cull_mask                :: godot.light3d_set_cull_mask
set_distance_fade_begin      :: godot.light3d_set_distance_fade_begin
set_distance_fade_length     :: godot.light3d_set_distance_fade_length
set_distance_fade_shadow     :: godot.light3d_set_distance_fade_shadow
set_editor_only              :: godot.light3d_set_editor_only
set_enable_distance_fade     :: godot.light3d_set_enable_distance_fade
set_negative                 :: godot.light3d_set_negative
set_param                    :: godot.light3d_set_param
set_projector                :: godot.light3d_set_projector
set_shadow                   :: godot.light3d_set_shadow
set_shadow_caster_mask       :: godot.light3d_set_shadow_caster_mask
set_shadow_reverse_cull_face :: godot.light3d_set_shadow_reverse_cull_face
set_temperature              :: godot.light3d_set_temperature
