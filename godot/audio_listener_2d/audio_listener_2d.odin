// Short names for the AudioListener2D procs of package godot: `audio_listener_2d.clear_current(...)` is
// `godot.audio_listener2d_clear_current(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_listener_2d

import "../../godot"

AudioListener2D :: godot.AudioListener2D

clear_current :: godot.audio_listener2d_clear_current
is_current    :: godot.audio_listener2d_is_current
make_current  :: godot.audio_listener2d_make_current
