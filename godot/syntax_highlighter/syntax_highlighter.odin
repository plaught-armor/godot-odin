// Short names for the SyntaxHighlighter procs of package godot: `syntax_highlighter.clear_highlighting_cache(...)` is
// `godot.syntax_highlighter_clear_highlighting_cache(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package syntax_highlighter

import "../../godot"

SyntaxHighlighter :: godot.SyntaxHighlighter

clear_highlighting_cache     :: godot.syntax_highlighter_clear_highlighting_cache
get_line_syntax_highlighting :: godot.syntax_highlighter_get_line_syntax_highlighting
get_text_edit                :: godot.syntax_highlighter_get_text_edit
update_cache                 :: godot.syntax_highlighter_update_cache
