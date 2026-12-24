// Short names for the AudioBusLayout procs of package godot: `AudioBusLayout.generate_from_server_bus_layout(...)` is
// `godot.audio_bus_layout_generate_from_server_bus_layout(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package AudioBusLayout

import "../../godot"

AudioBusLayout :: godot.AudioBusLayout

generate_from_server_bus_layout :: godot.audio_bus_layout_generate_from_server_bus_layout
set_server_bus_layout           :: godot.audio_bus_layout_set_server_bus_layout
