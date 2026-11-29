// Short names for the GLTFBufferView procs of package godot: `gltf_buffer_view.from_dictionary(...)` is
// `godot.gltf_buffer_view_from_dictionary(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_buffer_view

import "../../godot"

GLTFBufferView :: godot.GLTFBufferView

from_dictionary       :: godot.gltf_buffer_view_from_dictionary
get_buffer            :: godot.gltf_buffer_view_get_buffer
get_byte_length       :: godot.gltf_buffer_view_get_byte_length
get_byte_offset       :: godot.gltf_buffer_view_get_byte_offset
get_byte_stride       :: godot.gltf_buffer_view_get_byte_stride
get_indices           :: godot.gltf_buffer_view_get_indices
get_vertex_attributes :: godot.gltf_buffer_view_get_vertex_attributes
load_buffer_view_data :: godot.gltf_buffer_view_load_buffer_view_data
set_buffer            :: godot.gltf_buffer_view_set_buffer
set_byte_length       :: godot.gltf_buffer_view_set_byte_length
set_byte_offset       :: godot.gltf_buffer_view_set_byte_offset
set_byte_stride       :: godot.gltf_buffer_view_set_byte_stride
set_indices           :: godot.gltf_buffer_view_set_indices
set_vertex_attributes :: godot.gltf_buffer_view_set_vertex_attributes
to_dictionary         :: godot.gltf_buffer_view_to_dictionary
