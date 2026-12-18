// Short names for the OS procs of package godot: `OS.add_logger(...)` is
// `godot.os_add_logger(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package OS

import "../../godot"

OS :: godot.OS

singleton                               :: godot.os_singleton

add_logger                              :: godot.os_add_logger
alert                                   :: godot.os_alert
close_midi_inputs                       :: godot.os_close_midi_inputs
crash                                   :: godot.os_crash
create_instance                         :: godot.os_create_instance
create_process                          :: godot.os_create_process
delay_msec                              :: godot.os_delay_msec
delay_usec                              :: godot.os_delay_usec
execute                                 :: godot.os_execute
execute_with_pipe                       :: godot.os_execute_with_pipe
find_keycode_from_string                :: godot.os_find_keycode_from_string
get_cache_dir                           :: godot.os_get_cache_dir
get_cmdline_args                        :: godot.os_get_cmdline_args
get_cmdline_user_args                   :: godot.os_get_cmdline_user_args
get_config_dir                          :: godot.os_get_config_dir
get_connected_midi_inputs               :: godot.os_get_connected_midi_inputs
get_data_dir                            :: godot.os_get_data_dir
get_distribution_name                   :: godot.os_get_distribution_name
get_entropy                             :: godot.os_get_entropy
get_environment                         :: godot.os_get_environment
get_executable_path                     :: godot.os_get_executable_path
get_granted_permissions                 :: godot.os_get_granted_permissions
get_keycode_string                      :: godot.os_get_keycode_string
get_locale                              :: godot.os_get_locale
get_locale_language                     :: godot.os_get_locale_language
get_low_processor_usage_mode_sleep_usec :: godot.os_get_low_processor_usage_mode_sleep_usec
get_main_thread_id                      :: godot.os_get_main_thread_id
get_memory_info                         :: godot.os_get_memory_info
get_model_name                          :: godot.os_get_model_name
get_name                                :: godot.os_get_name
get_preferred_locales                   :: godot.os_get_preferred_locales
get_process_exit_code                   :: godot.os_get_process_exit_code
get_process_id                          :: godot.os_get_process_id
get_processor_count                     :: godot.os_get_processor_count
get_processor_name                      :: godot.os_get_processor_name
get_restart_on_exit_arguments           :: godot.os_get_restart_on_exit_arguments
get_static_memory_peak_usage            :: godot.os_get_static_memory_peak_usage
get_static_memory_usage                 :: godot.os_get_static_memory_usage
get_stderr_type                         :: godot.os_get_stderr_type
get_stdin_type                          :: godot.os_get_stdin_type
get_stdout_type                         :: godot.os_get_stdout_type
get_system_ca_certificates              :: godot.os_get_system_ca_certificates
get_system_dir                          :: godot.os_get_system_dir
get_system_font_path                    :: godot.os_get_system_font_path
get_system_font_path_for_text           :: godot.os_get_system_font_path_for_text
get_system_fonts                        :: godot.os_get_system_fonts
get_temp_dir                            :: godot.os_get_temp_dir
get_thread_caller_id                    :: godot.os_get_thread_caller_id
get_unique_id                           :: godot.os_get_unique_id
get_user_data_dir                       :: godot.os_get_user_data_dir
get_version                             :: godot.os_get_version
get_version_alias                       :: godot.os_get_version_alias
get_video_adapter_driver_info           :: godot.os_get_video_adapter_driver_info
has_environment                         :: godot.os_has_environment
has_feature                             :: godot.os_has_feature
is_debug_build                          :: godot.os_is_debug_build
is_delta_smoothing_enabled              :: godot.os_is_delta_smoothing_enabled
is_in_low_processor_usage_mode          :: godot.os_is_in_low_processor_usage_mode
is_keycode_unicode                      :: godot.os_is_keycode_unicode
is_process_running                      :: godot.os_is_process_running
is_restart_on_exit_set                  :: godot.os_is_restart_on_exit_set
is_sandboxed                            :: godot.os_is_sandboxed
is_stdout_verbose                       :: godot.os_is_stdout_verbose
is_userfs_persistent                    :: godot.os_is_userfs_persistent
kill                                    :: godot.os_kill
move_to_trash                           :: godot.os_move_to_trash
open_midi_inputs                        :: godot.os_open_midi_inputs
open_with_program                       :: godot.os_open_with_program
read_buffer_from_stdin                  :: godot.os_read_buffer_from_stdin
read_string_from_stdin                  :: godot.os_read_string_from_stdin
remove_logger                           :: godot.os_remove_logger
request_permission                      :: godot.os_request_permission
request_permissions                     :: godot.os_request_permissions
revoke_granted_permissions              :: godot.os_revoke_granted_permissions
set_delta_smoothing                     :: godot.os_set_delta_smoothing
set_environment                         :: godot.os_set_environment
set_low_processor_usage_mode            :: godot.os_set_low_processor_usage_mode
set_low_processor_usage_mode_sleep_usec :: godot.os_set_low_processor_usage_mode_sleep_usec
set_restart_on_exit                     :: godot.os_set_restart_on_exit
set_thread_name                         :: godot.os_set_thread_name
set_use_file_access_save_and_swap       :: godot.os_set_use_file_access_save_and_swap
shell_open                              :: godot.os_shell_open
shell_show_in_file_manager              :: godot.os_shell_show_in_file_manager
unset_environment                       :: godot.os_unset_environment
