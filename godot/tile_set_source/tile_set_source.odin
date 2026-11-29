// Short names for the TileSetSource procs of package godot: `tile_set_source.get_alternative_tile_id(...)` is
// `godot.tile_set_source_get_alternative_tile_id(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package tile_set_source

import "../../godot"

TileSetSource :: godot.TileSetSource

get_alternative_tile_id     :: godot.tile_set_source_get_alternative_tile_id
get_alternative_tiles_count :: godot.tile_set_source_get_alternative_tiles_count
get_tile_id                 :: godot.tile_set_source_get_tile_id
get_tiles_count             :: godot.tile_set_source_get_tiles_count
has_alternative_tile        :: godot.tile_set_source_has_alternative_tile
has_tile                    :: godot.tile_set_source_has_tile
