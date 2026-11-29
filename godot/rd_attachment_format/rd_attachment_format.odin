// Short names for the RDAttachmentFormat procs of package godot: `rd_attachment_format.get_format(...)` is
// `godot.rd_attachment_format_get_format(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package rd_attachment_format

import "../../godot"

RDAttachmentFormat :: godot.RDAttachmentFormat

get_format      :: godot.rd_attachment_format_get_format
get_samples     :: godot.rd_attachment_format_get_samples
get_usage_flags :: godot.rd_attachment_format_get_usage_flags
set_format      :: godot.rd_attachment_format_set_format
set_samples     :: godot.rd_attachment_format_set_samples
set_usage_flags :: godot.rd_attachment_format_set_usage_flags
