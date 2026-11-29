// Short names for the ShaderInclude procs of package godot: `shader_include.get_code(...)` is
// `godot.shader_include_get_code(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package shader_include

import "../../godot"

ShaderInclude :: godot.ShaderInclude

get_code :: godot.shader_include_get_code
set_code :: godot.shader_include_set_code
