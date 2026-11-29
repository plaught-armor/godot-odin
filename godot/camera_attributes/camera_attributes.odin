// Short names for the CameraAttributes procs of package godot: `camera_attributes.get_auto_exposure_scale(...)` is
// `godot.camera_attributes_get_auto_exposure_scale(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package camera_attributes

import "../../godot"

CameraAttributes :: godot.CameraAttributes

get_auto_exposure_scale   :: godot.camera_attributes_get_auto_exposure_scale
get_auto_exposure_speed   :: godot.camera_attributes_get_auto_exposure_speed
get_exposure_multiplier   :: godot.camera_attributes_get_exposure_multiplier
get_exposure_sensitivity  :: godot.camera_attributes_get_exposure_sensitivity
is_auto_exposure_enabled  :: godot.camera_attributes_is_auto_exposure_enabled
set_auto_exposure_enabled :: godot.camera_attributes_set_auto_exposure_enabled
set_auto_exposure_scale   :: godot.camera_attributes_set_auto_exposure_scale
set_auto_exposure_speed   :: godot.camera_attributes_set_auto_exposure_speed
set_exposure_multiplier   :: godot.camera_attributes_set_exposure_multiplier
set_exposure_sensitivity  :: godot.camera_attributes_set_exposure_sensitivity
