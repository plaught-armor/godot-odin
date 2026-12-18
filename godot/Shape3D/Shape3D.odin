// Short names for the Shape3D procs of package godot: `Shape3D.get_custom_solver_bias(...)` is
// `godot.shape3d_get_custom_solver_bias(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Shape3D

import "../../godot"

Shape3D :: godot.Shape3D

get_custom_solver_bias :: godot.shape3d_get_custom_solver_bias
get_debug_mesh         :: godot.shape3d_get_debug_mesh
get_margin             :: godot.shape3d_get_margin
set_custom_solver_bias :: godot.shape3d_set_custom_solver_bias
set_margin             :: godot.shape3d_set_margin
