// Short names for the GPUParticles3D procs of package godot: `GPUParticles3D.capture_aabb(...)` is
// `godot.gpu_particles3d_capture_aabb(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package GPUParticles3D

import "../../godot"

GPUParticles3D :: godot.GPUParticles3D

MAX_DRAW_PASSES :: godot.GPUParticles3D_MAX_DRAW_PASSES

capture_aabb                       :: godot.gpu_particles3d_capture_aabb
convert_from_particles             :: godot.gpu_particles3d_convert_from_particles
emit_particle                      :: godot.gpu_particles3d_emit_particle
get_amount                         :: godot.gpu_particles3d_get_amount
get_amount_ratio                   :: godot.gpu_particles3d_get_amount_ratio
get_collision_base_size            :: godot.gpu_particles3d_get_collision_base_size
get_draw_order                     :: godot.gpu_particles3d_get_draw_order
get_draw_pass_mesh                 :: godot.gpu_particles3d_get_draw_pass_mesh
get_draw_passes                    :: godot.gpu_particles3d_get_draw_passes
get_explosiveness_ratio            :: godot.gpu_particles3d_get_explosiveness_ratio
get_fixed_fps                      :: godot.gpu_particles3d_get_fixed_fps
get_fractional_delta               :: godot.gpu_particles3d_get_fractional_delta
get_interp_to_end                  :: godot.gpu_particles3d_get_interp_to_end
get_interpolate                    :: godot.gpu_particles3d_get_interpolate
get_lifetime                       :: godot.gpu_particles3d_get_lifetime
get_one_shot                       :: godot.gpu_particles3d_get_one_shot
get_pre_process_time               :: godot.gpu_particles3d_get_pre_process_time
get_process_material               :: godot.gpu_particles3d_get_process_material
get_randomness_ratio               :: godot.gpu_particles3d_get_randomness_ratio
get_seed                           :: godot.gpu_particles3d_get_seed
get_skin                           :: godot.gpu_particles3d_get_skin
get_speed_scale                    :: godot.gpu_particles3d_get_speed_scale
get_sub_emitter                    :: godot.gpu_particles3d_get_sub_emitter
get_trail_lifetime                 :: godot.gpu_particles3d_get_trail_lifetime
get_transform_align                :: godot.gpu_particles3d_get_transform_align
get_transform_align_axis           :: godot.gpu_particles3d_get_transform_align_axis
get_transform_align_channel_filter :: godot.gpu_particles3d_get_transform_align_channel_filter
get_use_fixed_seed                 :: godot.gpu_particles3d_get_use_fixed_seed
get_use_local_coordinates          :: godot.gpu_particles3d_get_use_local_coordinates
get_visibility_aabb                :: godot.gpu_particles3d_get_visibility_aabb
is_emitting                        :: godot.gpu_particles3d_is_emitting
is_trail_enabled                   :: godot.gpu_particles3d_is_trail_enabled
request_particles_process          :: godot.gpu_particles3d_request_particles_process
restart                            :: godot.gpu_particles3d_restart
set_amount                         :: godot.gpu_particles3d_set_amount
set_amount_ratio                   :: godot.gpu_particles3d_set_amount_ratio
set_collision_base_size            :: godot.gpu_particles3d_set_collision_base_size
set_draw_order                     :: godot.gpu_particles3d_set_draw_order
set_draw_pass_mesh                 :: godot.gpu_particles3d_set_draw_pass_mesh
set_draw_passes                    :: godot.gpu_particles3d_set_draw_passes
set_emitting                       :: godot.gpu_particles3d_set_emitting
set_explosiveness_ratio            :: godot.gpu_particles3d_set_explosiveness_ratio
set_fixed_fps                      :: godot.gpu_particles3d_set_fixed_fps
set_fractional_delta               :: godot.gpu_particles3d_set_fractional_delta
set_interp_to_end                  :: godot.gpu_particles3d_set_interp_to_end
set_interpolate                    :: godot.gpu_particles3d_set_interpolate
set_lifetime                       :: godot.gpu_particles3d_set_lifetime
set_one_shot                       :: godot.gpu_particles3d_set_one_shot
set_pre_process_time               :: godot.gpu_particles3d_set_pre_process_time
set_process_material               :: godot.gpu_particles3d_set_process_material
set_randomness_ratio               :: godot.gpu_particles3d_set_randomness_ratio
set_seed                           :: godot.gpu_particles3d_set_seed
set_skin                           :: godot.gpu_particles3d_set_skin
set_speed_scale                    :: godot.gpu_particles3d_set_speed_scale
set_sub_emitter                    :: godot.gpu_particles3d_set_sub_emitter
set_trail_enabled                  :: godot.gpu_particles3d_set_trail_enabled
set_trail_lifetime                 :: godot.gpu_particles3d_set_trail_lifetime
set_transform_align                :: godot.gpu_particles3d_set_transform_align
set_transform_align_axis           :: godot.gpu_particles3d_set_transform_align_axis
set_transform_align_channel_filter :: godot.gpu_particles3d_set_transform_align_channel_filter
set_use_fixed_seed                 :: godot.gpu_particles3d_set_use_fixed_seed
set_use_local_coordinates          :: godot.gpu_particles3d_set_use_local_coordinates
set_visibility_aabb                :: godot.gpu_particles3d_set_visibility_aabb
signal_finished                    :: godot.gpu_particles3d_signal_finished
