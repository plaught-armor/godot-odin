// Short names for the MeshInstance2D procs of package godot: `mesh_instance_2d.get_mesh(...)` is
// `godot.mesh_instance2d_get_mesh(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package mesh_instance_2d

import "../../godot"

MeshInstance2D :: godot.MeshInstance2D

get_mesh               :: godot.mesh_instance2d_get_mesh
get_texture            :: godot.mesh_instance2d_get_texture
set_mesh               :: godot.mesh_instance2d_set_mesh
set_texture            :: godot.mesh_instance2d_set_texture
signal_texture_changed :: godot.mesh_instance2d_signal_texture_changed
