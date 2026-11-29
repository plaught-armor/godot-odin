// Short names for the StyleBox procs of package godot: `style_box.draw(...)` is
// `godot.style_box_draw(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package style_box

import "../../godot"

StyleBox :: godot.StyleBox

draw                   :: godot.style_box_draw
get_content_margin     :: godot.style_box_get_content_margin
get_current_item_drawn :: godot.style_box_get_current_item_drawn
get_margin             :: godot.style_box_get_margin
get_minimum_size       :: godot.style_box_get_minimum_size
get_offset             :: godot.style_box_get_offset
set_content_margin     :: godot.style_box_set_content_margin
set_content_margin_all :: godot.style_box_set_content_margin_all
test_mask              :: godot.style_box_test_mask
