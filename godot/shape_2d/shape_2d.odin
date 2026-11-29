// Short names for the Shape2D procs of package godot: `shape_2d.collide(...)` is
// `godot.shape2d_collide(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package shape_2d

import "../../godot"

Shape2D :: godot.Shape2D

collide                              :: godot.shape2d_collide
collide_and_get_contacts             :: godot.shape2d_collide_and_get_contacts
collide_with_motion                  :: godot.shape2d_collide_with_motion
collide_with_motion_and_get_contacts :: godot.shape2d_collide_with_motion_and_get_contacts
draw                                 :: godot.shape2d_draw
get_custom_solver_bias               :: godot.shape2d_get_custom_solver_bias
get_rect                             :: godot.shape2d_get_rect
set_custom_solver_bias               :: godot.shape2d_set_custom_solver_bias
