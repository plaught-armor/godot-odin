// Short names for the RDShaderFile procs of package godot: `rd_shader_file.get_base_error(...)` is
// `godot.rd_shader_file_get_base_error(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_shader_file

import "../../godot"

RDShaderFile :: godot.RDShaderFile

get_base_error   :: godot.rd_shader_file_get_base_error
get_spirv        :: godot.rd_shader_file_get_spirv
get_version_list :: godot.rd_shader_file_get_version_list
set_base_error   :: godot.rd_shader_file_set_base_error
set_bytecode     :: godot.rd_shader_file_set_bytecode
