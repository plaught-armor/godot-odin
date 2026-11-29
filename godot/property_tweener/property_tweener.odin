// Short names for the PropertyTweener procs of package godot: `property_tweener.as_relative(...)` is
// `godot.property_tweener_as_relative(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package property_tweener

import "../../godot"

PropertyTweener :: godot.PropertyTweener

as_relative             :: godot.property_tweener_as_relative
from                    :: godot.property_tweener_from
from_current            :: godot.property_tweener_from_current
set_custom_interpolator :: godot.property_tweener_set_custom_interpolator
set_delay               :: godot.property_tweener_set_delay
set_ease                :: godot.property_tweener_set_ease
set_trans               :: godot.property_tweener_set_trans
