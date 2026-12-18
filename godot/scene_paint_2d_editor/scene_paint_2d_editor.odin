// Short names for the ScenePaint2DEditor procs of package godot: `scene_paint_2d_editor.get_painted_scene(...)` is
// `godot.scene_paint2d_editor_get_painted_scene(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package scene_paint_2d_editor

import "../../godot"

ScenePaint2DEditor :: godot.ScenePaint2DEditor

get_painted_scene         :: godot.scene_paint2d_editor_get_painted_scene
register_scene_provider   :: godot.scene_paint2d_editor_register_scene_provider
set_painted_scene         :: godot.scene_paint2d_editor_set_painted_scene
signal_scene_painted      :: godot.scene_paint2d_editor_signal_scene_painted
unregister_scene_provider :: godot.scene_paint2d_editor_unregister_scene_provider
