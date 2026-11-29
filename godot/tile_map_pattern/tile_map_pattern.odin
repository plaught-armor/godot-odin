// Short names for the TileMapPattern procs of package godot: `tile_map_pattern.get_cell_alternative_tile(...)` is
// `godot.tile_map_pattern_get_cell_alternative_tile(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tile_map_pattern

import "../../godot"

TileMapPattern :: godot.TileMapPattern

get_cell_alternative_tile :: godot.tile_map_pattern_get_cell_alternative_tile
get_cell_atlas_coords     :: godot.tile_map_pattern_get_cell_atlas_coords
get_cell_source_id        :: godot.tile_map_pattern_get_cell_source_id
get_size                  :: godot.tile_map_pattern_get_size
get_used_cells            :: godot.tile_map_pattern_get_used_cells
has_cell                  :: godot.tile_map_pattern_has_cell
is_empty                  :: godot.tile_map_pattern_is_empty
remove_cell               :: godot.tile_map_pattern_remove_cell
set_cell                  :: godot.tile_map_pattern_set_cell
set_size                  :: godot.tile_map_pattern_set_size
