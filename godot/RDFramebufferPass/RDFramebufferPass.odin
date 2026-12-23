// Short names for the RDFramebufferPass procs of package godot: `RDFramebufferPass.get_color_attachments(...)` is
// `godot.rd_framebuffer_pass_get_color_attachments(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package RDFramebufferPass

import "../../godot"

RDFramebufferPass :: godot.RDFramebufferPass

ATTACHMENT_UNUSED :: godot.RDFramebufferPass_ATTACHMENT_UNUSED

get_color_attachments    :: godot.rd_framebuffer_pass_get_color_attachments
get_depth_attachment     :: godot.rd_framebuffer_pass_get_depth_attachment
get_input_attachments    :: godot.rd_framebuffer_pass_get_input_attachments
get_preserve_attachments :: godot.rd_framebuffer_pass_get_preserve_attachments
get_resolve_attachments  :: godot.rd_framebuffer_pass_get_resolve_attachments
set_color_attachments    :: godot.rd_framebuffer_pass_set_color_attachments
set_depth_attachment     :: godot.rd_framebuffer_pass_set_depth_attachment
set_input_attachments    :: godot.rd_framebuffer_pass_set_input_attachments
set_preserve_attachments :: godot.rd_framebuffer_pass_set_preserve_attachments
set_resolve_attachments  :: godot.rd_framebuffer_pass_set_resolve_attachments
