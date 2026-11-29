// Short names for the XRInterfaceExtension procs of package godot: `xr_interface_extension.add_blit(...)` is
// `godot.xr_interface_extension_add_blit(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package xr_interface_extension

import "../../godot"

XRInterfaceExtension :: godot.XRInterfaceExtension

add_blit                  :: godot.xr_interface_extension_add_blit
get_color_texture         :: godot.xr_interface_extension_get_color_texture
get_depth_texture         :: godot.xr_interface_extension_get_depth_texture
get_render_target_texture :: godot.xr_interface_extension_get_render_target_texture
get_velocity_texture      :: godot.xr_interface_extension_get_velocity_texture
