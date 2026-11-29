// Short names for the NavigationMeshGenerator procs of package godot: `navigation_mesh_generator.bake(...)` is
// `godot.navigation_mesh_generator_bake(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package navigation_mesh_generator

import "../../godot"

NavigationMeshGenerator :: godot.NavigationMeshGenerator

singleton                      :: godot.navigation_mesh_generator_singleton

bake                           :: godot.navigation_mesh_generator_bake
bake_from_source_geometry_data :: godot.navigation_mesh_generator_bake_from_source_geometry_data
clear                          :: godot.navigation_mesh_generator_clear
parse_source_geometry_data     :: godot.navigation_mesh_generator_parse_source_geometry_data
