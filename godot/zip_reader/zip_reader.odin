// Short names for the ZIPReader procs of package godot: `zip_reader.close(...)` is
// `godot.zip_reader_close(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package zip_reader

import "../../godot"

ZIPReader :: godot.ZIPReader

close                 :: godot.zip_reader_close
file_exists           :: godot.zip_reader_file_exists
get_compression_level :: godot.zip_reader_get_compression_level
get_files             :: godot.zip_reader_get_files
open                  :: godot.zip_reader_open
read_file             :: godot.zip_reader_read_file
