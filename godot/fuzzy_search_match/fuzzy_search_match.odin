// Short names for the FuzzySearchMatch procs of package godot: `fuzzy_search_match.get_matched_substrings(...)` is
// `godot.fuzzy_search_match_get_matched_substrings(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package fuzzy_search_match

import "../../godot"

FuzzySearchMatch :: godot.FuzzySearchMatch

get_matched_substrings :: godot.fuzzy_search_match_get_matched_substrings
get_original_index     :: godot.fuzzy_search_match_get_original_index
get_score              :: godot.fuzzy_search_match_get_score
get_target             :: godot.fuzzy_search_match_get_target
set_original_index     :: godot.fuzzy_search_match_set_original_index
set_score              :: godot.fuzzy_search_match_set_score
set_target             :: godot.fuzzy_search_match_set_target
