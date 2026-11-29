// Short names for the GodotInstance procs of package godot: `godot_instance.focus_in(...)` is
// `godot.godot_instance_focus_in(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package godot_instance

import "../../godot"

GodotInstance :: godot.GodotInstance

focus_in   :: godot.godot_instance_focus_in
focus_out  :: godot.godot_instance_focus_out
is_started :: godot.godot_instance_is_started
iteration  :: godot.godot_instance_iteration
pause      :: godot.godot_instance_pause
resume     :: godot.godot_instance_resume
start      :: godot.godot_instance_start
