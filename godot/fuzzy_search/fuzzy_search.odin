// Short names for the FuzzySearch procs of package godot: `fuzzy_search.get_case_sensitive(...)` is
// `godot.fuzzy_search_get_case_sensitive(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package fuzzy_search

import "../../godot"

FuzzySearch :: godot.FuzzySearch

get_case_sensitive    :: godot.fuzzy_search_get_case_sensitive
get_filter_cutoff     :: godot.fuzzy_search_get_filter_cutoff
get_filter_factor     :: godot.fuzzy_search_get_filter_factor
get_filter_low_scores :: godot.fuzzy_search_get_filter_low_scores
get_max_misses        :: godot.fuzzy_search_get_max_misses
get_max_results       :: godot.fuzzy_search_get_max_results
get_start_offset      :: godot.fuzzy_search_get_start_offset
get_use_exact_tokens  :: godot.fuzzy_search_get_use_exact_tokens
search                :: godot.fuzzy_search_search
search_all            :: godot.fuzzy_search_search_all
set_case_sensitive    :: godot.fuzzy_search_set_case_sensitive
set_filter_cutoff     :: godot.fuzzy_search_set_filter_cutoff
set_filter_factor     :: godot.fuzzy_search_set_filter_factor
set_filter_low_scores :: godot.fuzzy_search_set_filter_low_scores
set_max_misses        :: godot.fuzzy_search_set_max_misses
set_max_results       :: godot.fuzzy_search_set_max_results
set_start_offset      :: godot.fuzzy_search_set_start_offset
set_use_exact_tokens  :: godot.fuzzy_search_set_use_exact_tokens
