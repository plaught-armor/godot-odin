// Short names for the TextureStreaming procs of package godot: `texture_streaming.flush_texture_streaming(...)` is
// `godot.texture_streaming_flush_texture_streaming(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package texture_streaming

import "../../godot"

TextureStreaming :: godot.TextureStreaming

singleton                     :: godot.texture_streaming_singleton

flush_texture_streaming       :: godot.texture_streaming_flush_texture_streaming
get_max_lod_override          :: godot.texture_streaming_get_max_lod_override
get_memory_budget_bytes_used  :: godot.texture_streaming_get_memory_budget_bytes_used
get_memory_budget_mb_override :: godot.texture_streaming_get_memory_budget_mb_override
get_min_lod_override          :: godot.texture_streaming_get_min_lod_override
set_max_lod_override          :: godot.texture_streaming_set_max_lod_override
set_memory_budget_mb_override :: godot.texture_streaming_set_memory_budget_mb_override
set_min_lod_override          :: godot.texture_streaming_set_min_lod_override
signal_flush_completed        :: godot.texture_streaming_signal_flush_completed
