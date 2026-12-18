// Short names for the FoldableContainer procs of package godot: `foldable_container.add_title_bar_control(...)` is
// `godot.foldable_container_add_title_bar_control(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package foldable_container

import "../../godot"

FoldableContainer :: godot.FoldableContainer

add_title_bar_control           :: godot.foldable_container_add_title_bar_control
expand                          :: godot.foldable_container_expand
fold                            :: godot.foldable_container_fold
get_foldable_group              :: godot.foldable_container_get_foldable_group
get_language                    :: godot.foldable_container_get_language
get_title                       :: godot.foldable_container_get_title
get_title_alignment             :: godot.foldable_container_get_title_alignment
get_title_bar_control           :: godot.foldable_container_get_title_bar_control
get_title_bar_control_count     :: godot.foldable_container_get_title_bar_control_count
get_title_position              :: godot.foldable_container_get_title_position
get_title_text_direction        :: godot.foldable_container_get_title_text_direction
get_title_text_overrun_behavior :: godot.foldable_container_get_title_text_overrun_behavior
is_folded                       :: godot.foldable_container_is_folded
remove_title_bar_control        :: godot.foldable_container_remove_title_bar_control
set_foldable_group              :: godot.foldable_container_set_foldable_group
set_folded                      :: godot.foldable_container_set_folded
set_language                    :: godot.foldable_container_set_language
set_title                       :: godot.foldable_container_set_title
set_title_alignment             :: godot.foldable_container_set_title_alignment
set_title_position              :: godot.foldable_container_set_title_position
set_title_text_direction        :: godot.foldable_container_set_title_text_direction
set_title_text_overrun_behavior :: godot.foldable_container_set_title_text_overrun_behavior
signal_folding_changed          :: godot.foldable_container_signal_folding_changed
