// Short names for the Container procs of package godot: `Container.fit_child_in_rect(...)` is
// `godot.container_fit_child_in_rect(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Container

import "../../godot"

Container :: godot.Container

NOTIFICATION_PRE_SORT_CHILDREN :: godot.Container_NOTIFICATION_PRE_SORT_CHILDREN
NOTIFICATION_SORT_CHILDREN     :: godot.Container_NOTIFICATION_SORT_CHILDREN

fit_child_in_rect        :: godot.container_fit_child_in_rect
is_accessibility_region  :: godot.container_is_accessibility_region
queue_sort               :: godot.container_queue_sort
set_accessibility_region :: godot.container_set_accessibility_region
signal_pre_sort_children :: godot.container_signal_pre_sort_children
signal_sort_children     :: godot.container_signal_sort_children
