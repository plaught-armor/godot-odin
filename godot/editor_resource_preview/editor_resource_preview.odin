// Short names for the EditorResourcePreview procs of package godot: `editor_resource_preview.add_preview_generator(...)` is
// `godot.editor_resource_preview_add_preview_generator(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_resource_preview

import "../../godot"

EditorResourcePreview :: godot.EditorResourcePreview

add_preview_generator         :: godot.editor_resource_preview_add_preview_generator
check_for_invalidation        :: godot.editor_resource_preview_check_for_invalidation
queue_edited_resource_preview :: godot.editor_resource_preview_queue_edited_resource_preview
queue_resource_preview        :: godot.editor_resource_preview_queue_resource_preview
remove_preview_generator      :: godot.editor_resource_preview_remove_preview_generator
signal_preview_invalidated    :: godot.editor_resource_preview_signal_preview_invalidated
