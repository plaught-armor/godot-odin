// Short names for the Material procs of package godot: `Material.create_placeholder(...)` is
// `godot.material_create_placeholder(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Material

import "../../godot"

Material :: godot.Material

RENDER_PRIORITY_MAX :: godot.Material_RENDER_PRIORITY_MAX
RENDER_PRIORITY_MIN :: godot.Material_RENDER_PRIORITY_MIN

create_placeholder         :: godot.material_create_placeholder
get_next_pass              :: godot.material_get_next_pass
get_render_priority        :: godot.material_get_render_priority
inspect_native_shader_code :: godot.material_inspect_native_shader_code
set_next_pass              :: godot.material_set_next_pass
set_render_priority        :: godot.material_set_render_priority
