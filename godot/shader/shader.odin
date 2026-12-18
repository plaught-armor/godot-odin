// Short names for the Shader procs of package godot: `shader.get_code(...)` is
// `godot.shader_get_code(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package shader

import "../../godot"

Shader :: godot.Shader

get_code                      :: godot.shader_get_code
get_default_texture_parameter :: godot.shader_get_default_texture_parameter
get_mode                      :: godot.shader_get_mode
get_shader_uniform_list       :: godot.shader_get_shader_uniform_list
inspect_native_shader_code    :: godot.shader_inspect_native_shader_code
set_code                      :: godot.shader_set_code
set_default_texture_parameter :: godot.shader_set_default_texture_parameter
set_include_path              :: godot.shader_set_include_path
