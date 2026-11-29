// Short names for the AudioListener3D procs of package godot: `audio_listener_3d.clear_current(...)` is
// `godot.audio_listener3d_clear_current(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package audio_listener_3d

import "../../godot"

AudioListener3D :: godot.AudioListener3D

clear_current          :: godot.audio_listener3d_clear_current
get_doppler_tracking   :: godot.audio_listener3d_get_doppler_tracking
get_listener_transform :: godot.audio_listener3d_get_listener_transform
is_current             :: godot.audio_listener3d_is_current
make_current           :: godot.audio_listener3d_make_current
set_doppler_tracking   :: godot.audio_listener3d_set_doppler_tracking
