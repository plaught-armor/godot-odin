// Short names for the BitMap procs of package godot: `bit_map.create(...)` is
// `godot.bit_map_create(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package bit_map

import "../../godot"

BitMap :: godot.BitMap

convert_to_image        :: godot.bit_map_convert_to_image
create                  :: godot.bit_map_create
create_from_image_alpha :: godot.bit_map_create_from_image_alpha
get_bit                 :: godot.bit_map_get_bit
get_bitv                :: godot.bit_map_get_bitv
get_size                :: godot.bit_map_get_size
get_true_bit_count      :: godot.bit_map_get_true_bit_count
grow_mask               :: godot.bit_map_grow_mask
opaque_to_polygons      :: godot.bit_map_opaque_to_polygons
resize                  :: godot.bit_map_resize
set_bit                 :: godot.bit_map_set_bit
set_bit_rect            :: godot.bit_map_set_bit_rect
set_bitv                :: godot.bit_map_set_bitv
