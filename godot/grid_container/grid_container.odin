// Short names for the GridContainer procs of package godot: `grid_container.get_columns(...)` is
// `godot.grid_container_get_columns(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package grid_container

import "../../godot"

GridContainer :: godot.GridContainer

get_columns :: godot.grid_container_get_columns
set_columns :: godot.grid_container_set_columns
