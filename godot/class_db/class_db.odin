// Short names for the ClassDB procs of package godot: `class_db.can_instantiate(...)` is
// `godot.class_db_can_instantiate(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package class_db

import "../../godot"

ClassDB :: godot.ClassDB

singleton                        :: godot.class_db_singleton

can_instantiate                  :: godot.class_db_can_instantiate
class_call_static                :: godot.class_db_class_call_static
class_exists                     :: godot.class_db_class_exists
class_get_api_type               :: godot.class_db_class_get_api_type
class_get_enum_constants         :: godot.class_db_class_get_enum_constants
class_get_enum_list              :: godot.class_db_class_get_enum_list
class_get_integer_constant       :: godot.class_db_class_get_integer_constant
class_get_integer_constant_enum  :: godot.class_db_class_get_integer_constant_enum
class_get_integer_constant_list  :: godot.class_db_class_get_integer_constant_list
class_get_method_argument_count  :: godot.class_db_class_get_method_argument_count
class_get_method_list            :: godot.class_db_class_get_method_list
class_get_property               :: godot.class_db_class_get_property
class_get_property_default_value :: godot.class_db_class_get_property_default_value
class_get_property_getter        :: godot.class_db_class_get_property_getter
class_get_property_list          :: godot.class_db_class_get_property_list
class_get_property_setter        :: godot.class_db_class_get_property_setter
class_get_signal                 :: godot.class_db_class_get_signal
class_get_signal_list            :: godot.class_db_class_get_signal_list
class_has_enum                   :: godot.class_db_class_has_enum
class_has_integer_constant       :: godot.class_db_class_has_integer_constant
class_has_method                 :: godot.class_db_class_has_method
class_has_signal                 :: godot.class_db_class_has_signal
class_set_property               :: godot.class_db_class_set_property
get_class_list                   :: godot.class_db_get_class_list
get_inheriters_from_class        :: godot.class_db_get_inheriters_from_class
get_parent_class                 :: godot.class_db_get_parent_class
instantiate                      :: godot.class_db_instantiate
is_class_enabled                 :: godot.class_db_is_class_enabled
is_class_enum_bitfield           :: godot.class_db_is_class_enum_bitfield
is_class_exposed                 :: godot.class_db_is_class_exposed
is_parent_class                  :: godot.class_db_is_parent_class
