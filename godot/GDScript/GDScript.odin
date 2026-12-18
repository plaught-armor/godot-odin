// Short names for the GDScript procs of package godot: `GDScript.new(...)` is
// `godot.gd_script_new(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package GDScript

import "../../godot"

GDScript :: godot.GDScript

new :: godot.gd_script_new
