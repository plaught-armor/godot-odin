// Short names for the BlitMaterial procs of package godot: `blit_material.get_blend_mode(...)` is
// `godot.blit_material_get_blend_mode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package blit_material

import "../../godot"

BlitMaterial :: godot.BlitMaterial

get_blend_mode :: godot.blit_material_get_blend_mode
set_blend_mode :: godot.blit_material_set_blend_mode
