// Short names for the RDPipelineShader procs of package godot: `rd_pipeline_shader.get_shader(...)` is
// `godot.rd_pipeline_shader_get_shader(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_pipeline_shader

import "../../godot"

RDPipelineShader :: godot.RDPipelineShader

get_shader                   :: godot.rd_pipeline_shader_get_shader
get_specialization_constants :: godot.rd_pipeline_shader_get_specialization_constants
set_shader                   :: godot.rd_pipeline_shader_set_shader
set_specialization_constants :: godot.rd_pipeline_shader_set_specialization_constants
