// Short names for the CodeHighlighter procs of package godot: `code_highlighter.add_color_region(...)` is
// `godot.code_highlighter_add_color_region(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package code_highlighter

import "../../godot"

CodeHighlighter :: godot.CodeHighlighter

add_color_region            :: godot.code_highlighter_add_color_region
add_keyword_color           :: godot.code_highlighter_add_keyword_color
add_member_keyword_color    :: godot.code_highlighter_add_member_keyword_color
clear_color_regions         :: godot.code_highlighter_clear_color_regions
clear_keyword_colors        :: godot.code_highlighter_clear_keyword_colors
clear_member_keyword_colors :: godot.code_highlighter_clear_member_keyword_colors
get_color_regions           :: godot.code_highlighter_get_color_regions
get_function_color          :: godot.code_highlighter_get_function_color
get_keyword_color           :: godot.code_highlighter_get_keyword_color
get_keyword_colors          :: godot.code_highlighter_get_keyword_colors
get_member_keyword_color    :: godot.code_highlighter_get_member_keyword_color
get_member_keyword_colors   :: godot.code_highlighter_get_member_keyword_colors
get_member_variable_color   :: godot.code_highlighter_get_member_variable_color
get_number_color            :: godot.code_highlighter_get_number_color
get_symbol_color            :: godot.code_highlighter_get_symbol_color
has_color_region            :: godot.code_highlighter_has_color_region
has_keyword_color           :: godot.code_highlighter_has_keyword_color
has_member_keyword_color    :: godot.code_highlighter_has_member_keyword_color
remove_color_region         :: godot.code_highlighter_remove_color_region
remove_keyword_color        :: godot.code_highlighter_remove_keyword_color
remove_member_keyword_color :: godot.code_highlighter_remove_member_keyword_color
set_color_regions           :: godot.code_highlighter_set_color_regions
set_function_color          :: godot.code_highlighter_set_function_color
set_keyword_colors          :: godot.code_highlighter_set_keyword_colors
set_member_keyword_colors   :: godot.code_highlighter_set_member_keyword_colors
set_member_variable_color   :: godot.code_highlighter_set_member_variable_color
set_number_color            :: godot.code_highlighter_set_number_color
set_symbol_color            :: godot.code_highlighter_set_symbol_color
