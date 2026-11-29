// Short names for the ShaderIncludeDB procs of package godot: `shader_include_db.get_built_in_include_file(...)` is
// `godot.shader_include_db_get_built_in_include_file(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package shader_include_db

import "../../godot"

ShaderIncludeDB :: godot.ShaderIncludeDB

get_built_in_include_file   :: godot.shader_include_db_get_built_in_include_file
has_built_in_include_file   :: godot.shader_include_db_has_built_in_include_file
list_built_in_include_files :: godot.shader_include_db_list_built_in_include_files
