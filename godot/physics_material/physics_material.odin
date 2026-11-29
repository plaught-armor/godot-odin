// Short names for the PhysicsMaterial procs of package godot: `physics_material.get_bounce(...)` is
// `godot.physics_material_get_bounce(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package physics_material

import "../../godot"

PhysicsMaterial :: godot.PhysicsMaterial

get_bounce    :: godot.physics_material_get_bounce
get_friction  :: godot.physics_material_get_friction
is_absorbent  :: godot.physics_material_is_absorbent
is_rough      :: godot.physics_material_is_rough
set_absorbent :: godot.physics_material_set_absorbent
set_bounce    :: godot.physics_material_set_bounce
set_friction  :: godot.physics_material_set_friction
set_rough     :: godot.physics_material_set_rough
