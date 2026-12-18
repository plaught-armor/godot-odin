// Short names for the WebRTCPeerConnection procs of package godot: `web_rtc_peer_connection.add_ice_candidate(...)` is
// `godot.web_rtc_peer_connection_add_ice_candidate(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package web_rtc_peer_connection

import "../../godot"

WebRTCPeerConnection :: godot.WebRTCPeerConnection

add_ice_candidate                  :: godot.web_rtc_peer_connection_add_ice_candidate
close                              :: godot.web_rtc_peer_connection_close
create_data_channel                :: godot.web_rtc_peer_connection_create_data_channel
create_offer                       :: godot.web_rtc_peer_connection_create_offer
get_connection_state               :: godot.web_rtc_peer_connection_get_connection_state
get_gathering_state                :: godot.web_rtc_peer_connection_get_gathering_state
get_signaling_state                :: godot.web_rtc_peer_connection_get_signaling_state
initialize                         :: godot.web_rtc_peer_connection_initialize
poll                               :: godot.web_rtc_peer_connection_poll
set_default_extension              :: godot.web_rtc_peer_connection_set_default_extension
set_local_description              :: godot.web_rtc_peer_connection_set_local_description
set_remote_description             :: godot.web_rtc_peer_connection_set_remote_description
signal_data_channel_received       :: godot.web_rtc_peer_connection_signal_data_channel_received
signal_ice_candidate_created       :: godot.web_rtc_peer_connection_signal_ice_candidate_created
signal_session_description_created :: godot.web_rtc_peer_connection_signal_session_description_created
