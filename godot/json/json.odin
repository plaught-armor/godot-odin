// Short names for the JSON procs of package godot: `json.from_native(...)` is
// `godot.json_from_native(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package json

import "../../godot"

JSON :: godot.JSON

from_native       :: godot.json_from_native
get_data          :: godot.json_get_data
get_error_line    :: godot.json_get_error_line
get_error_message :: godot.json_get_error_message
get_parsed_text   :: godot.json_get_parsed_text
parse             :: godot.json_parse
parse_string      :: godot.json_parse_string
set_data          :: godot.json_set_data
stringify         :: godot.json_stringify
to_native         :: godot.json_to_native
