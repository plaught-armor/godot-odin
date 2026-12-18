// Short names for the Compositor procs of package godot: `Compositor.get_compositor_effects(...)` is
// `godot.compositor_get_compositor_effects(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Compositor

import "../../godot"

Compositor :: godot.Compositor

get_compositor_effects :: godot.compositor_get_compositor_effects
set_compositor_effects :: godot.compositor_set_compositor_effects
