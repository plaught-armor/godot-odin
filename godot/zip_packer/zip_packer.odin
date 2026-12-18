// Short names for the ZIPPacker procs of package godot: `zip_packer.add_directory(...)` is
// `godot.zip_packer_add_directory(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package zip_packer

import "../../godot"

ZIPPacker :: godot.ZIPPacker

add_directory         :: godot.zip_packer_add_directory
close                 :: godot.zip_packer_close
close_file            :: godot.zip_packer_close_file
get_compression_level :: godot.zip_packer_get_compression_level
open                  :: godot.zip_packer_open
open_file             :: godot.zip_packer_open_file
set_compression_level :: godot.zip_packer_set_compression_level
start_file            :: godot.zip_packer_start_file
write_file            :: godot.zip_packer_write_file
