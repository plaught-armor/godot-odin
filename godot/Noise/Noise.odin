// Short names for the Noise procs of package godot: `Noise.get_image(...)` is
// `godot.noise_get_image(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Noise

import "../../godot"

Noise :: godot.Noise

get_image             :: godot.noise_get_image
get_image_3d          :: godot.noise_get_image_3d
get_noise_1d          :: godot.noise_get_noise_1d
get_noise_2d          :: godot.noise_get_noise_2d
get_noise_2dv         :: godot.noise_get_noise_2dv
get_noise_3d          :: godot.noise_get_noise_3d
get_noise_3dv         :: godot.noise_get_noise_3dv
get_seamless_image    :: godot.noise_get_seamless_image
get_seamless_image_3d :: godot.noise_get_seamless_image_3d
