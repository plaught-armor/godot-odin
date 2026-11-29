// Short names for the GLTFAccessor procs of package godot: `gltf_accessor.from_dictionary(...)` is
// `godot.gltf_accessor_from_dictionary(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_accessor

import "../../godot"

GLTFAccessor :: godot.GLTFAccessor

from_dictionary                   :: godot.gltf_accessor_from_dictionary
get_accessor_type                 :: godot.gltf_accessor_get_accessor_type
get_buffer_view                   :: godot.gltf_accessor_get_buffer_view
get_byte_offset                   :: godot.gltf_accessor_get_byte_offset
get_component_type                :: godot.gltf_accessor_get_component_type
get_count                         :: godot.gltf_accessor_get_count
get_max                           :: godot.gltf_accessor_get_max
get_min                           :: godot.gltf_accessor_get_min
get_normalized                    :: godot.gltf_accessor_get_normalized
get_sparse_count                  :: godot.gltf_accessor_get_sparse_count
get_sparse_indices_buffer_view    :: godot.gltf_accessor_get_sparse_indices_buffer_view
get_sparse_indices_byte_offset    :: godot.gltf_accessor_get_sparse_indices_byte_offset
get_sparse_indices_component_type :: godot.gltf_accessor_get_sparse_indices_component_type
get_sparse_values_buffer_view     :: godot.gltf_accessor_get_sparse_values_buffer_view
get_sparse_values_byte_offset     :: godot.gltf_accessor_get_sparse_values_byte_offset
get_type                          :: godot.gltf_accessor_get_type
set_accessor_type                 :: godot.gltf_accessor_set_accessor_type
set_buffer_view                   :: godot.gltf_accessor_set_buffer_view
set_byte_offset                   :: godot.gltf_accessor_set_byte_offset
set_component_type                :: godot.gltf_accessor_set_component_type
set_count                         :: godot.gltf_accessor_set_count
set_max                           :: godot.gltf_accessor_set_max
set_min                           :: godot.gltf_accessor_set_min
set_normalized                    :: godot.gltf_accessor_set_normalized
set_sparse_count                  :: godot.gltf_accessor_set_sparse_count
set_sparse_indices_buffer_view    :: godot.gltf_accessor_set_sparse_indices_buffer_view
set_sparse_indices_byte_offset    :: godot.gltf_accessor_set_sparse_indices_byte_offset
set_sparse_indices_component_type :: godot.gltf_accessor_set_sparse_indices_component_type
set_sparse_values_buffer_view     :: godot.gltf_accessor_set_sparse_values_buffer_view
set_sparse_values_byte_offset     :: godot.gltf_accessor_set_sparse_values_byte_offset
set_type                          :: godot.gltf_accessor_set_type
to_dictionary                     :: godot.gltf_accessor_to_dictionary
