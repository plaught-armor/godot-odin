// Short names for the DirAccess procs of package godot: `dir_access.change_dir(...)` is
// `godot.dir_access_change_dir(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package dir_access

import "../../godot"

DirAccess :: godot.DirAccess

change_dir                  :: godot.dir_access_change_dir
copy                        :: godot.dir_access_copy
copy_absolute               :: godot.dir_access_copy_absolute
create_link                 :: godot.dir_access_create_link
create_temp                 :: godot.dir_access_create_temp
current_is_dir              :: godot.dir_access_current_is_dir
dir_exists                  :: godot.dir_access_dir_exists
dir_exists_absolute         :: godot.dir_access_dir_exists_absolute
file_exists                 :: godot.dir_access_file_exists
get_current_dir             :: godot.dir_access_get_current_dir
get_current_drive           :: godot.dir_access_get_current_drive
get_directories             :: godot.dir_access_get_directories
get_directories_at          :: godot.dir_access_get_directories_at
get_drive_count             :: godot.dir_access_get_drive_count
get_drive_label             :: godot.dir_access_get_drive_label
get_drive_name              :: godot.dir_access_get_drive_name
get_files                   :: godot.dir_access_get_files
get_files_at                :: godot.dir_access_get_files_at
get_filesystem_type         :: godot.dir_access_get_filesystem_type
get_include_hidden          :: godot.dir_access_get_include_hidden
get_include_navigational    :: godot.dir_access_get_include_navigational
get_next                    :: godot.dir_access_get_next
get_open_error              :: godot.dir_access_get_open_error
get_space_left              :: godot.dir_access_get_space_left
is_bundle                   :: godot.dir_access_is_bundle
is_case_sensitive           :: godot.dir_access_is_case_sensitive
is_equivalent               :: godot.dir_access_is_equivalent
is_link                     :: godot.dir_access_is_link
list_dir_begin              :: godot.dir_access_list_dir_begin
list_dir_end                :: godot.dir_access_list_dir_end
make_dir                    :: godot.dir_access_make_dir
make_dir_absolute           :: godot.dir_access_make_dir_absolute
make_dir_recursive          :: godot.dir_access_make_dir_recursive
make_dir_recursive_absolute :: godot.dir_access_make_dir_recursive_absolute
open                        :: godot.dir_access_open
read_link                   :: godot.dir_access_read_link
remove                      :: godot.dir_access_remove
remove_absolute             :: godot.dir_access_remove_absolute
rename                      :: godot.dir_access_rename
rename_absolute             :: godot.dir_access_rename_absolute
set_include_hidden          :: godot.dir_access_set_include_hidden
set_include_navigational    :: godot.dir_access_set_include_navigational
