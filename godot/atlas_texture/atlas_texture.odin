// Short names for the AtlasTexture procs of package godot: `atlas_texture.get_atlas(...)` is
// `godot.atlas_texture_get_atlas(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package atlas_texture

import "../../godot"

AtlasTexture :: godot.AtlasTexture

get_atlas       :: godot.atlas_texture_get_atlas
get_margin      :: godot.atlas_texture_get_margin
get_region      :: godot.atlas_texture_get_region
has_filter_clip :: godot.atlas_texture_has_filter_clip
set_atlas       :: godot.atlas_texture_set_atlas
set_filter_clip :: godot.atlas_texture_set_filter_clip
set_margin      :: godot.atlas_texture_set_margin
set_region      :: godot.atlas_texture_set_region
