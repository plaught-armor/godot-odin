// Short names for the RDVertexAttribute procs of package godot: `rd_vertex_attribute.get_binding(...)` is
// `godot.rd_vertex_attribute_get_binding(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_vertex_attribute

import "../../godot"

RDVertexAttribute :: godot.RDVertexAttribute

get_binding   :: godot.rd_vertex_attribute_get_binding
get_format    :: godot.rd_vertex_attribute_get_format
get_frequency :: godot.rd_vertex_attribute_get_frequency
get_location  :: godot.rd_vertex_attribute_get_location
get_offset    :: godot.rd_vertex_attribute_get_offset
get_stride    :: godot.rd_vertex_attribute_get_stride
set_binding   :: godot.rd_vertex_attribute_set_binding
set_format    :: godot.rd_vertex_attribute_set_format
set_frequency :: godot.rd_vertex_attribute_set_frequency
set_location  :: godot.rd_vertex_attribute_set_location
set_offset    :: godot.rd_vertex_attribute_set_offset
set_stride    :: godot.rd_vertex_attribute_set_stride
