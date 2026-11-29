// Short names for the HTTPClient procs of package godot: `http_client.close(...)` is
// `godot.http_client_close(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package http_client

import "../../godot"

HTTPClient :: godot.HTTPClient

close                              :: godot.http_client_close
connect_to_host                    :: godot.http_client_connect_to_host
get_connection                     :: godot.http_client_get_connection
get_read_chunk_size                :: godot.http_client_get_read_chunk_size
get_response_body_length           :: godot.http_client_get_response_body_length
get_response_code                  :: godot.http_client_get_response_code
get_response_headers               :: godot.http_client_get_response_headers
get_response_headers_as_dictionary :: godot.http_client_get_response_headers_as_dictionary
get_status                         :: godot.http_client_get_status
has_response                       :: godot.http_client_has_response
is_blocking_mode_enabled           :: godot.http_client_is_blocking_mode_enabled
is_response_chunked                :: godot.http_client_is_response_chunked
poll                               :: godot.http_client_poll
query_string_from_dict             :: godot.http_client_query_string_from_dict
read_response_body_chunk           :: godot.http_client_read_response_body_chunk
request                            :: godot.http_client_request
request_raw                        :: godot.http_client_request_raw
set_blocking_mode                  :: godot.http_client_set_blocking_mode
set_connection                     :: godot.http_client_set_connection
set_http_proxy                     :: godot.http_client_set_http_proxy
set_https_proxy                    :: godot.http_client_set_https_proxy
set_read_chunk_size                :: godot.http_client_set_read_chunk_size
