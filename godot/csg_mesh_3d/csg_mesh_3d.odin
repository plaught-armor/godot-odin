// Short names for the CSGMesh3D procs of package godot: `csg_mesh_3d.get_material(...)` is
// `godot.csg_mesh3d_get_material(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package csg_mesh_3d

import "../../godot"

CSGMesh3D :: godot.CSGMesh3D

get_material :: godot.csg_mesh3d_get_material
get_mesh     :: godot.csg_mesh3d_get_mesh
set_material :: godot.csg_mesh3d_set_material
set_mesh     :: godot.csg_mesh3d_set_mesh
