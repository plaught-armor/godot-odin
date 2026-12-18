// Short names for the AnimationLibrary procs of package godot: `animation_library.add_animation(...)` is
// `godot.animation_library_add_animation(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package animation_library

import "../../godot"

AnimationLibrary :: godot.AnimationLibrary

add_animation            :: godot.animation_library_add_animation
get_animation            :: godot.animation_library_get_animation
get_animation_list       :: godot.animation_library_get_animation_list
get_animation_list_size  :: godot.animation_library_get_animation_list_size
has_animation            :: godot.animation_library_has_animation
remove_animation         :: godot.animation_library_remove_animation
rename_animation         :: godot.animation_library_rename_animation
signal_animation_added   :: godot.animation_library_signal_animation_added
signal_animation_changed :: godot.animation_library_signal_animation_changed
signal_animation_removed :: godot.animation_library_signal_animation_removed
signal_animation_renamed :: godot.animation_library_signal_animation_renamed
