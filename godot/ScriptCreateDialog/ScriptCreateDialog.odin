// Short names for the ScriptCreateDialog procs of package godot: `ScriptCreateDialog.config(...)` is
// `godot.script_create_dialog_config(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ScriptCreateDialog

import "../../godot"

ScriptCreateDialog :: godot.ScriptCreateDialog

config                :: godot.script_create_dialog_config
signal_script_created :: godot.script_create_dialog_signal_script_created
