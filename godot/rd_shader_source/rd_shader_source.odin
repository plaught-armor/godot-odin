// Short names for the RDShaderSource procs of package godot: `rd_shader_source.get_language(...)` is
// `godot.rd_shader_source_get_language(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_shader_source

import "../../godot"

RDShaderSource :: godot.RDShaderSource

get_language     :: godot.rd_shader_source_get_language
get_stage_source :: godot.rd_shader_source_get_stage_source
set_language     :: godot.rd_shader_source_set_language
set_stage_source :: godot.rd_shader_source_set_stage_source
