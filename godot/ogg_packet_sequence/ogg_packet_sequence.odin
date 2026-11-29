// Short names for the OggPacketSequence procs of package godot: `ogg_packet_sequence.get_length(...)` is
// `godot.ogg_packet_sequence_get_length(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ogg_packet_sequence

import "../../godot"

OggPacketSequence :: godot.OggPacketSequence

get_length                   :: godot.ogg_packet_sequence_get_length
get_packet_data              :: godot.ogg_packet_sequence_get_packet_data
get_packet_granule_positions :: godot.ogg_packet_sequence_get_packet_granule_positions
get_sampling_rate            :: godot.ogg_packet_sequence_get_sampling_rate
set_packet_data              :: godot.ogg_packet_sequence_set_packet_data
set_packet_granule_positions :: godot.ogg_packet_sequence_set_packet_granule_positions
set_sampling_rate            :: godot.ogg_packet_sequence_set_sampling_rate
