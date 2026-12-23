# Arguments without their default

Part of the [API outline](../api.md). Where the engine gives an argument a default value, the Odin
proc has it too, so a call can leave the argument out. These arguments are the exceptions: pass
them. Either no Odin constant is the value, as for a `String` with text in it, or a later argument
of the same method is such a one, or the proc is written by hand and does not declare it.
`tools/api_check_gen.py` writes this page.

- [Arguments to pass](#arguments-to-pass)

## Arguments to pass

| Proc | Argument | The engine's default |
|---|---|---|
| `string_format` | `placeholder` | `"{_}"` |
| `string_lpad` | `character` | `" "` |
| `string_rpad` | `character` | `" "` |
| `transform2d_looking_at` | `target` | `Vector2(0, 0)` |
| `quaternion_get_euler` | `order` | `2` |
| `basis_get_euler` | `order` | `2` |
| `basis_looking_at` | `up` | `Vector3(0, 1, 0)` |
| `basis_looking_at` | `use_model_front` | `false` |
| `basis_from_euler` | `order` | `2` |
| `transform3d_looking_at` | `up` | `Vector3(0, 1, 0)` |
| `transform3d_looking_at` | `use_model_front` | `false` |
| `projection_create_perspective` | `flip_fov` | `false` |
| `projection_create_orthogonal_aspect` | `flip_fov` | `false` |
| `projection_create_frustum_aspect` | `flip_fov` | `false` |
| `string_name_format` | `placeholder` | `"{_}"` |
| `string_name_lpad` | `character` | `" "` |
| `string_name_rpad` | `character` | `" "` |
| `audio_stream_playback_polyphonic_play_stream` | `from_offset` | `0` |
| `audio_stream_playback_polyphonic_play_stream` | `volume_db` | `0` |
| `audio_stream_playback_polyphonic_play_stream` | `pitch_scale` | `1.0` |
| `audio_stream_playback_polyphonic_play_stream` | `playback_type` | `0` |
| `audio_stream_playback_polyphonic_play_stream` | `bus` | `&"Master"` |
| `code_edit_set_code_region_tags` | `start` | `"region"` |
| `code_edit_set_code_region_tags` | `end` | `"endregion"` |
| `code_edit_join_lines` | `line_ending` | `" "` |
| `crypto_generate_self_signed_certificate` | `issuer_name` | `"CN=myserver,O=myorganisation,C=IT"` |
| `crypto_generate_self_signed_certificate` | `not_before` | `"20140101000000"` |
| `crypto_generate_self_signed_certificate` | `not_after` | `"20340101000000"` |
| `editor_command_palette_add_command` | `shortcut_text` | `"None"` |
| `file_access_get_csv_line` | `delim` | `","` |
| `file_access_store_csv_line` | `delim` | `","` |
| `java_script_bridge_download_buffer` | `mime` | `"application/octet-stream"` |
| `os_alert` | `title` | `"Alert!"` |
| `pck_packer_pck_start` | `alignment` | `32` |
| `pck_packer_pck_start` | `key` | `"0000000000000000000000000000000000000000000000000000000000000000"` |
| `packet_peer_udp_bind` | `bind_address` | `"*"` |
| `rich_text_label_push_list` | `bullet` | `"•"` |
| `stream_peer_tcp_bind` | `host` | `"*"` |
| `tcp_server_listen` | `bind_address` | `"*"` |
| `udp_server_listen` | `bind_address` | `"*"` |
| `upnp_discover` | `timeout` | `2000` |
| `upnp_discover` | `ttl` | `2` |
| `upnp_discover` | `device_filter` | `"InternetGatewayDevice"` |
| `upnp_add_port_mapping` | `port_internal` | `0` |
| `upnp_add_port_mapping` | `desc` | `""` |
| `upnp_add_port_mapping` | `proto` | `"UDP"` |
| `upnp_delete_port_mapping` | `proto` | `"UDP"` |
| `upnp_device_add_port_mapping` | `port_internal` | `0` |
| `upnp_device_add_port_mapping` | `desc` | `""` |
| `upnp_device_add_port_mapping` | `proto` | `"UDP"` |
| `upnp_device_delete_port_mapping` | `proto` | `"UDP"` |
| `web_socket_multiplayer_peer_create_server` | `bind_address` | `"*"` |
