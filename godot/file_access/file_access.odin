// Short names for the FileAccess procs of package godot: `file_access.close(...)` is
// `godot.file_access_close(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package file_access

import "../../godot"

FileAccess :: godot.FileAccess

close                         :: godot.file_access_close
create_temp                   :: godot.file_access_create_temp
eof_reached                   :: godot.file_access_eof_reached
file_exists                   :: godot.file_access_file_exists
flush                         :: godot.file_access_flush
get_16                        :: godot.file_access_get_16
get_32                        :: godot.file_access_get_32
get_64                        :: godot.file_access_get_64
get_8                         :: godot.file_access_get_8
get_access_time               :: godot.file_access_get_access_time
get_as_text                   :: godot.file_access_get_as_text
get_buffer                    :: godot.file_access_get_buffer
get_csv_line                  :: godot.file_access_get_csv_line
get_double                    :: godot.file_access_get_double
get_error                     :: godot.file_access_get_error
get_extended_attribute        :: godot.file_access_get_extended_attribute
get_extended_attribute_string :: godot.file_access_get_extended_attribute_string
get_extended_attributes_list  :: godot.file_access_get_extended_attributes_list
get_file_as_bytes             :: godot.file_access_get_file_as_bytes
get_file_as_string            :: godot.file_access_get_file_as_string
get_float                     :: godot.file_access_get_float
get_half                      :: godot.file_access_get_half
get_hidden_attribute          :: godot.file_access_get_hidden_attribute
get_length                    :: godot.file_access_get_length
get_line                      :: godot.file_access_get_line
get_md5                       :: godot.file_access_get_md5
get_modified_time             :: godot.file_access_get_modified_time
get_open_error                :: godot.file_access_get_open_error
get_pascal_string             :: godot.file_access_get_pascal_string
get_path                      :: godot.file_access_get_path
get_path_absolute             :: godot.file_access_get_path_absolute
get_position                  :: godot.file_access_get_position
get_read_only_attribute       :: godot.file_access_get_read_only_attribute
get_real                      :: godot.file_access_get_real
get_sha256                    :: godot.file_access_get_sha256
get_size                      :: godot.file_access_get_size
get_unix_permissions          :: godot.file_access_get_unix_permissions
get_var                       :: godot.file_access_get_var
is_big_endian                 :: godot.file_access_is_big_endian
is_open                       :: godot.file_access_is_open
open                          :: godot.file_access_open
open_compressed               :: godot.file_access_open_compressed
open_encrypted                :: godot.file_access_open_encrypted
open_encrypted_with_pass      :: godot.file_access_open_encrypted_with_pass
remove_extended_attribute     :: godot.file_access_remove_extended_attribute
resize                        :: godot.file_access_resize
seek                          :: godot.file_access_seek
seek_end                      :: godot.file_access_seek_end
set_big_endian                :: godot.file_access_set_big_endian
set_extended_attribute        :: godot.file_access_set_extended_attribute
set_extended_attribute_string :: godot.file_access_set_extended_attribute_string
set_hidden_attribute          :: godot.file_access_set_hidden_attribute
set_read_only_attribute       :: godot.file_access_set_read_only_attribute
set_unix_permissions          :: godot.file_access_set_unix_permissions
store_16                      :: godot.file_access_store_16
store_32                      :: godot.file_access_store_32
store_64                      :: godot.file_access_store_64
store_8                       :: godot.file_access_store_8
store_buffer                  :: godot.file_access_store_buffer
store_csv_line                :: godot.file_access_store_csv_line
store_double                  :: godot.file_access_store_double
store_float                   :: godot.file_access_store_float
store_half                    :: godot.file_access_store_half
store_line                    :: godot.file_access_store_line
store_pascal_string           :: godot.file_access_store_pascal_string
store_real                    :: godot.file_access_store_real
store_string                  :: godot.file_access_store_string
store_var                     :: godot.file_access_store_var
