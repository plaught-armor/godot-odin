// Short names for the ShaderMaterial procs of package godot: `shader_material.get_shader(...)` is
// `godot.shader_material_get_shader(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package shader_material

import "../../godot"

ShaderMaterial :: godot.ShaderMaterial

get_shader           :: godot.shader_material_get_shader
get_shader_parameter :: godot.shader_material_get_shader_parameter
set_shader           :: godot.shader_material_set_shader
set_shader_parameter :: godot.shader_material_set_shader_parameter
