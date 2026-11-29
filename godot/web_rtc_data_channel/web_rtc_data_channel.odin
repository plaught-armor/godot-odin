// Short names for the WebRTCDataChannel procs of package godot: `web_rtc_data_channel.close(...)` is
// `godot.web_rtc_data_channel_close(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package web_rtc_data_channel

import "../../godot"

WebRTCDataChannel :: godot.WebRTCDataChannel

close                    :: godot.web_rtc_data_channel_close
get_buffered_amount      :: godot.web_rtc_data_channel_get_buffered_amount
get_id                   :: godot.web_rtc_data_channel_get_id
get_label                :: godot.web_rtc_data_channel_get_label
get_max_packet_life_time :: godot.web_rtc_data_channel_get_max_packet_life_time
get_max_retransmits      :: godot.web_rtc_data_channel_get_max_retransmits
get_protocol             :: godot.web_rtc_data_channel_get_protocol
get_ready_state          :: godot.web_rtc_data_channel_get_ready_state
get_write_mode           :: godot.web_rtc_data_channel_get_write_mode
is_negotiated            :: godot.web_rtc_data_channel_is_negotiated
is_ordered               :: godot.web_rtc_data_channel_is_ordered
poll                     :: godot.web_rtc_data_channel_poll
set_write_mode           :: godot.web_rtc_data_channel_set_write_mode
was_string_packet        :: godot.web_rtc_data_channel_was_string_packet
