// Short names for the RandomNumberGenerator procs of package godot: `random_number_generator.get_seed(...)` is
// `godot.random_number_generator_get_seed(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package random_number_generator

import "../../godot"

RandomNumberGenerator :: godot.RandomNumberGenerator

get_seed      :: godot.random_number_generator_get_seed
get_state     :: godot.random_number_generator_get_state
rand_weighted :: godot.random_number_generator_rand_weighted
randf         :: godot.random_number_generator_randf
randf_range   :: godot.random_number_generator_randf_range
randfn        :: godot.random_number_generator_randfn
randi         :: godot.random_number_generator_randi
randi_range   :: godot.random_number_generator_randi_range
randomize     :: godot.random_number_generator_randomize
set_seed      :: godot.random_number_generator_set_seed
set_state     :: godot.random_number_generator_set_state
