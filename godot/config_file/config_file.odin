// Short names for the ConfigFile procs of package godot: `config_file.clear(...)` is
// `godot.config_file_clear(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package config_file

import "../../godot"

ConfigFile :: godot.ConfigFile

clear               :: godot.config_file_clear
encode_to_text      :: godot.config_file_encode_to_text
erase_section       :: godot.config_file_erase_section
erase_section_key   :: godot.config_file_erase_section_key
get_section_keys    :: godot.config_file_get_section_keys
get_sections        :: godot.config_file_get_sections
get_value           :: godot.config_file_get_value
has_section         :: godot.config_file_has_section
has_section_key     :: godot.config_file_has_section_key
load                :: godot.config_file_load
load_encrypted      :: godot.config_file_load_encrypted
load_encrypted_pass :: godot.config_file_load_encrypted_pass
parse               :: godot.config_file_parse
save                :: godot.config_file_save
save_encrypted      :: godot.config_file_save_encrypted
save_encrypted_pass :: godot.config_file_save_encrypted_pass
set_value           :: godot.config_file_set_value
