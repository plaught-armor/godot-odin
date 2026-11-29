// Short names for the GLTFPhysicsBody procs of package godot: `gltf_physics_body.from_dictionary(...)` is
// `godot.gltf_physics_body_from_dictionary(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_physics_body

import "../../godot"

GLTFPhysicsBody :: godot.GLTFPhysicsBody

from_dictionary         :: godot.gltf_physics_body_from_dictionary
from_node               :: godot.gltf_physics_body_from_node
get_angular_velocity    :: godot.gltf_physics_body_get_angular_velocity
get_body_type           :: godot.gltf_physics_body_get_body_type
get_center_of_mass      :: godot.gltf_physics_body_get_center_of_mass
get_inertia_diagonal    :: godot.gltf_physics_body_get_inertia_diagonal
get_inertia_orientation :: godot.gltf_physics_body_get_inertia_orientation
get_inertia_tensor      :: godot.gltf_physics_body_get_inertia_tensor
get_linear_velocity     :: godot.gltf_physics_body_get_linear_velocity
get_mass                :: godot.gltf_physics_body_get_mass
set_angular_velocity    :: godot.gltf_physics_body_set_angular_velocity
set_body_type           :: godot.gltf_physics_body_set_body_type
set_center_of_mass      :: godot.gltf_physics_body_set_center_of_mass
set_inertia_diagonal    :: godot.gltf_physics_body_set_inertia_diagonal
set_inertia_orientation :: godot.gltf_physics_body_set_inertia_orientation
set_inertia_tensor      :: godot.gltf_physics_body_set_inertia_tensor
set_linear_velocity     :: godot.gltf_physics_body_set_linear_velocity
set_mass                :: godot.gltf_physics_body_set_mass
to_dictionary           :: godot.gltf_physics_body_to_dictionary
to_node                 :: godot.gltf_physics_body_to_node
