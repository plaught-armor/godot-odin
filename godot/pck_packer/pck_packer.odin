// Short names for the PCKPacker procs of package godot: `pck_packer.add_file(...)` is
// `godot.pck_packer_add_file(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package pck_packer

import "../../godot"

PCKPacker :: godot.PCKPacker

add_file             :: godot.pck_packer_add_file
add_file_from_buffer :: godot.pck_packer_add_file_from_buffer
add_file_removal     :: godot.pck_packer_add_file_removal
flush                :: godot.pck_packer_flush
pck_start            :: godot.pck_packer_pck_start
