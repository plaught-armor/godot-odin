// Short names for the XMLParser procs of package godot: `xml_parser.get_attribute_count(...)` is
// `godot.xml_parser_get_attribute_count(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xml_parser

import "../../godot"

XMLParser :: godot.XMLParser

get_attribute_count            :: godot.xml_parser_get_attribute_count
get_attribute_name             :: godot.xml_parser_get_attribute_name
get_attribute_value            :: godot.xml_parser_get_attribute_value
get_current_line               :: godot.xml_parser_get_current_line
get_named_attribute_value      :: godot.xml_parser_get_named_attribute_value
get_named_attribute_value_safe :: godot.xml_parser_get_named_attribute_value_safe
get_node_data                  :: godot.xml_parser_get_node_data
get_node_name                  :: godot.xml_parser_get_node_name
get_node_offset                :: godot.xml_parser_get_node_offset
get_node_type                  :: godot.xml_parser_get_node_type
has_attribute                  :: godot.xml_parser_has_attribute
is_empty                       :: godot.xml_parser_is_empty
open                           :: godot.xml_parser_open
open_buffer                    :: godot.xml_parser_open_buffer
read                           :: godot.xml_parser_read
seek                           :: godot.xml_parser_seek
skip_section                   :: godot.xml_parser_skip_section
