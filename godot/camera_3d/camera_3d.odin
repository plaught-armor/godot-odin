// Short names for the Camera3D procs of package godot: `camera_3d.clear_current(...)` is
// `godot.camera3d_clear_current(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package camera_3d

import "../../godot"

Camera3D :: godot.Camera3D

clear_current            :: godot.camera3d_clear_current
get_attributes           :: godot.camera3d_get_attributes
get_camera_projection    :: godot.camera3d_get_camera_projection
get_camera_rid           :: godot.camera3d_get_camera_rid
get_camera_transform     :: godot.camera3d_get_camera_transform
get_compositor           :: godot.camera3d_get_compositor
get_cull_mask            :: godot.camera3d_get_cull_mask
get_cull_mask_value      :: godot.camera3d_get_cull_mask_value
get_doppler_tracking     :: godot.camera3d_get_doppler_tracking
get_environment          :: godot.camera3d_get_environment
get_far                  :: godot.camera3d_get_far
get_fov                  :: godot.camera3d_get_fov
get_frustum              :: godot.camera3d_get_frustum
get_frustum_offset       :: godot.camera3d_get_frustum_offset
get_h_offset             :: godot.camera3d_get_h_offset
get_keep_aspect_mode     :: godot.camera3d_get_keep_aspect_mode
get_near                 :: godot.camera3d_get_near
get_projection           :: godot.camera3d_get_projection
get_pyramid_shape_rid    :: godot.camera3d_get_pyramid_shape_rid
get_size                 :: godot.camera3d_get_size
get_v_offset             :: godot.camera3d_get_v_offset
is_current               :: godot.camera3d_is_current
is_position_behind       :: godot.camera3d_is_position_behind
is_position_in_frustum   :: godot.camera3d_is_position_in_frustum
make_current             :: godot.camera3d_make_current
project_local_ray_normal :: godot.camera3d_project_local_ray_normal
project_position         :: godot.camera3d_project_position
project_ray_normal       :: godot.camera3d_project_ray_normal
project_ray_origin       :: godot.camera3d_project_ray_origin
set_attributes           :: godot.camera3d_set_attributes
set_compositor           :: godot.camera3d_set_compositor
set_cull_mask            :: godot.camera3d_set_cull_mask
set_cull_mask_value      :: godot.camera3d_set_cull_mask_value
set_current              :: godot.camera3d_set_current
set_doppler_tracking     :: godot.camera3d_set_doppler_tracking
set_environment          :: godot.camera3d_set_environment
set_far                  :: godot.camera3d_set_far
set_fov                  :: godot.camera3d_set_fov
set_frustum              :: godot.camera3d_set_frustum
set_frustum_offset       :: godot.camera3d_set_frustum_offset
set_h_offset             :: godot.camera3d_set_h_offset
set_keep_aspect_mode     :: godot.camera3d_set_keep_aspect_mode
set_near                 :: godot.camera3d_set_near
set_orthogonal           :: godot.camera3d_set_orthogonal
set_perspective          :: godot.camera3d_set_perspective
set_projection           :: godot.camera3d_set_projection
set_size                 :: godot.camera3d_set_size
set_v_offset             :: godot.camera3d_set_v_offset
unproject_position       :: godot.camera3d_unproject_position
