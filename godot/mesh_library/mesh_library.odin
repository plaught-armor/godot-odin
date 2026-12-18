// Short names for the MeshLibrary procs of package godot: `mesh_library.clear(...)` is
// `godot.mesh_library_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package mesh_library

import "../../godot"

MeshLibrary :: godot.MeshLibrary

clear                              :: godot.mesh_library_clear
create_item                        :: godot.mesh_library_create_item
find_item_by_name                  :: godot.mesh_library_find_item_by_name
get_item_category                  :: godot.mesh_library_get_item_category
get_item_count                     :: godot.mesh_library_get_item_count
get_item_list                      :: godot.mesh_library_get_item_list
get_item_mesh                      :: godot.mesh_library_get_item_mesh
get_item_mesh_cast_shadow          :: godot.mesh_library_get_item_mesh_cast_shadow
get_item_mesh_transform            :: godot.mesh_library_get_item_mesh_transform
get_item_name                      :: godot.mesh_library_get_item_name
get_item_navigation_layers         :: godot.mesh_library_get_item_navigation_layers
get_item_navigation_mesh           :: godot.mesh_library_get_item_navigation_mesh
get_item_navigation_mesh_transform :: godot.mesh_library_get_item_navigation_mesh_transform
get_item_preview                   :: godot.mesh_library_get_item_preview
get_item_shapes                    :: godot.mesh_library_get_item_shapes
get_last_unused_item_id            :: godot.mesh_library_get_last_unused_item_id
remove_item                        :: godot.mesh_library_remove_item
set_item_category                  :: godot.mesh_library_set_item_category
set_item_mesh                      :: godot.mesh_library_set_item_mesh
set_item_mesh_cast_shadow          :: godot.mesh_library_set_item_mesh_cast_shadow
set_item_mesh_transform            :: godot.mesh_library_set_item_mesh_transform
set_item_name                      :: godot.mesh_library_set_item_name
set_item_navigation_layers         :: godot.mesh_library_set_item_navigation_layers
set_item_navigation_mesh           :: godot.mesh_library_set_item_navigation_mesh
set_item_navigation_mesh_transform :: godot.mesh_library_set_item_navigation_mesh_transform
set_item_preview                   :: godot.mesh_library_set_item_preview
set_item_shapes                    :: godot.mesh_library_set_item_shapes
