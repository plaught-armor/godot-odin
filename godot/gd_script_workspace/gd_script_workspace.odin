// Short names for the GDScriptWorkspace procs of package godot: `gd_script_workspace.apply_new_signal(...)` is
// `godot.gd_script_workspace_apply_new_signal(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gd_script_workspace

import "../../godot"

GDScriptWorkspace :: godot.GDScriptWorkspace

apply_new_signal    :: godot.gd_script_workspace_apply_new_signal
didDeleteFiles      :: godot.gd_script_workspace_didDeleteFiles
generate_script_api :: godot.gd_script_workspace_generate_script_api
get_file_path       :: godot.gd_script_workspace_get_file_path
get_file_uri        :: godot.gd_script_workspace_get_file_uri
parse_local_script  :: godot.gd_script_workspace_parse_local_script
parse_script        :: godot.gd_script_workspace_parse_script
publish_diagnostics :: godot.gd_script_workspace_publish_diagnostics
