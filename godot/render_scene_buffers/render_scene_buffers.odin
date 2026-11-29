// Short names for the RenderSceneBuffers procs of package godot: `render_scene_buffers.configure(...)` is
// `godot.render_scene_buffers_configure(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package render_scene_buffers

import "../../godot"

RenderSceneBuffers :: godot.RenderSceneBuffers

configure :: godot.render_scene_buffers_configure
