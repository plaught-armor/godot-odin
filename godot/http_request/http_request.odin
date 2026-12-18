// Short names for the HTTPRequest procs of package godot: `http_request.cancel_request(...)` is
// `godot.http_request_cancel_request(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package http_request

import "../../godot"

HTTPRequest :: godot.HTTPRequest

cancel_request                :: godot.http_request_cancel_request
get_body_size                 :: godot.http_request_get_body_size
get_body_size_limit           :: godot.http_request_get_body_size_limit
get_download_chunk_size       :: godot.http_request_get_download_chunk_size
get_download_file             :: godot.http_request_get_download_file
get_downloaded_bytes          :: godot.http_request_get_downloaded_bytes
get_http_client_status        :: godot.http_request_get_http_client_status
get_max_redirects             :: godot.http_request_get_max_redirects
get_timeout                   :: godot.http_request_get_timeout
is_accepting_gzip             :: godot.http_request_is_accepting_gzip
is_appending_to_download_file :: godot.http_request_is_appending_to_download_file
is_keeping_partial_download   :: godot.http_request_is_keeping_partial_download
is_using_threads              :: godot.http_request_is_using_threads
request                       :: godot.http_request_request
request_raw                   :: godot.http_request_request_raw
set_accept_gzip               :: godot.http_request_set_accept_gzip
set_append_to_download_file   :: godot.http_request_set_append_to_download_file
set_body_size_limit           :: godot.http_request_set_body_size_limit
set_download_chunk_size       :: godot.http_request_set_download_chunk_size
set_download_file             :: godot.http_request_set_download_file
set_http_proxy                :: godot.http_request_set_http_proxy
set_https_proxy               :: godot.http_request_set_https_proxy
set_keep_partial_download     :: godot.http_request_set_keep_partial_download
set_max_redirects             :: godot.http_request_set_max_redirects
set_timeout                   :: godot.http_request_set_timeout
set_tls_options               :: godot.http_request_set_tls_options
set_use_threads               :: godot.http_request_set_use_threads
signal_request_completed      :: godot.http_request_signal_request_completed
