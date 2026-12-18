// Short names for the FileDialog procs of package godot: `file_dialog.add_filter(...)` is
// `godot.file_dialog_add_filter(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package file_dialog

import "../../godot"

FileDialog :: godot.FileDialog

add_filter                     :: godot.file_dialog_add_filter
add_option                     :: godot.file_dialog_add_option
clear_filename_filter          :: godot.file_dialog_clear_filename_filter
clear_filters                  :: godot.file_dialog_clear_filters
deselect_all                   :: godot.file_dialog_deselect_all
get_access                     :: godot.file_dialog_get_access
get_current_dir                :: godot.file_dialog_get_current_dir
get_current_file               :: godot.file_dialog_get_current_file
get_current_path               :: godot.file_dialog_get_current_path
get_display_mode               :: godot.file_dialog_get_display_mode
get_favorite_list              :: godot.file_dialog_get_favorite_list
get_file_mode                  :: godot.file_dialog_get_file_mode
get_filename_filter            :: godot.file_dialog_get_filename_filter
get_filters                    :: godot.file_dialog_get_filters
get_line_edit                  :: godot.file_dialog_get_line_edit
get_option_count               :: godot.file_dialog_get_option_count
get_option_default             :: godot.file_dialog_get_option_default
get_option_name                :: godot.file_dialog_get_option_name
get_option_values              :: godot.file_dialog_get_option_values
get_recent_list                :: godot.file_dialog_get_recent_list
get_root_subfolder             :: godot.file_dialog_get_root_subfolder
get_selected_options           :: godot.file_dialog_get_selected_options
get_use_native_dialog          :: godot.file_dialog_get_use_native_dialog
get_vbox                       :: godot.file_dialog_get_vbox
invalidate                     :: godot.file_dialog_invalidate
is_customization_flag_enabled  :: godot.file_dialog_is_customization_flag_enabled
is_mode_overriding_title       :: godot.file_dialog_is_mode_overriding_title
is_showing_hidden_files        :: godot.file_dialog_is_showing_hidden_files
popup_file_dialog              :: godot.file_dialog_popup_file_dialog
set_access                     :: godot.file_dialog_set_access
set_current_dir                :: godot.file_dialog_set_current_dir
set_current_file               :: godot.file_dialog_set_current_file
set_current_path               :: godot.file_dialog_set_current_path
set_customization_flag_enabled :: godot.file_dialog_set_customization_flag_enabled
set_display_mode               :: godot.file_dialog_set_display_mode
set_favorite_list              :: godot.file_dialog_set_favorite_list
set_file_mode                  :: godot.file_dialog_set_file_mode
set_filename_filter            :: godot.file_dialog_set_filename_filter
set_filters                    :: godot.file_dialog_set_filters
set_get_icon_callback          :: godot.file_dialog_set_get_icon_callback
set_get_thumbnail_callback     :: godot.file_dialog_set_get_thumbnail_callback
set_mode_overrides_title       :: godot.file_dialog_set_mode_overrides_title
set_option_count               :: godot.file_dialog_set_option_count
set_option_default             :: godot.file_dialog_set_option_default
set_option_name                :: godot.file_dialog_set_option_name
set_option_values              :: godot.file_dialog_set_option_values
set_recent_list                :: godot.file_dialog_set_recent_list
set_root_subfolder             :: godot.file_dialog_set_root_subfolder
set_show_hidden_files          :: godot.file_dialog_set_show_hidden_files
set_use_native_dialog          :: godot.file_dialog_set_use_native_dialog
signal_dir_selected            :: godot.file_dialog_signal_dir_selected
signal_file_selected           :: godot.file_dialog_signal_file_selected
signal_filename_filter_changed :: godot.file_dialog_signal_filename_filter_changed
signal_files_selected          :: godot.file_dialog_signal_files_selected
