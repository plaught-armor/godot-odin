// Short names for the ImageFormatLoaderExtension procs of package godot: `ImageFormatLoaderExtension.add_format_loader(...)` is
// `godot.image_format_loader_extension_add_format_loader(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package ImageFormatLoaderExtension

import "../../godot"

ImageFormatLoaderExtension :: godot.ImageFormatLoaderExtension

add_format_loader    :: godot.image_format_loader_extension_add_format_loader
remove_format_loader :: godot.image_format_loader_extension_remove_format_loader
