// Short names for the RDShaderSPIRV procs of package godot: `rd_shader_spirv.get_stage_bytecode(...)` is
// `godot.rd_shader_spirv_get_stage_bytecode(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_shader_spirv

import "../../godot"

RDShaderSPIRV :: godot.RDShaderSPIRV

get_stage_bytecode      :: godot.rd_shader_spirv_get_stage_bytecode
get_stage_compile_error :: godot.rd_shader_spirv_get_stage_compile_error
set_stage_bytecode      :: godot.rd_shader_spirv_set_stage_bytecode
set_stage_compile_error :: godot.rd_shader_spirv_set_stage_compile_error
