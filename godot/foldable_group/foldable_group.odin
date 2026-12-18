// Short names for the FoldableGroup procs of package godot: `foldable_group.get_containers(...)` is
// `godot.foldable_group_get_containers(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package foldable_group

import "../../godot"

FoldableGroup :: godot.FoldableGroup

get_containers         :: godot.foldable_group_get_containers
get_expanded_container :: godot.foldable_group_get_expanded_container
is_allow_folding_all   :: godot.foldable_group_is_allow_folding_all
set_allow_folding_all  :: godot.foldable_group_set_allow_folding_all
signal_expanded        :: godot.foldable_group_signal_expanded
