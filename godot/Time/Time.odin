// Short names for the Time procs of package godot: `Time.get_date_dict_from_system(...)` is
// `godot.time_get_date_dict_from_system(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Time

import "../../godot"

Time :: godot.Time

singleton                              :: godot.time_singleton

get_date_dict_from_system              :: godot.time_get_date_dict_from_system
get_date_dict_from_unix_time           :: godot.time_get_date_dict_from_unix_time
get_date_string_from_system            :: godot.time_get_date_string_from_system
get_date_string_from_unix_time         :: godot.time_get_date_string_from_unix_time
get_datetime_dict_from_datetime_string :: godot.time_get_datetime_dict_from_datetime_string
get_datetime_dict_from_system          :: godot.time_get_datetime_dict_from_system
get_datetime_dict_from_unix_time       :: godot.time_get_datetime_dict_from_unix_time
get_datetime_string_from_datetime_dict :: godot.time_get_datetime_string_from_datetime_dict
get_datetime_string_from_system        :: godot.time_get_datetime_string_from_system
get_datetime_string_from_unix_time     :: godot.time_get_datetime_string_from_unix_time
get_offset_string_from_offset_minutes  :: godot.time_get_offset_string_from_offset_minutes
get_ticks_msec                         :: godot.time_get_ticks_msec
get_ticks_usec                         :: godot.time_get_ticks_usec
get_time_dict_from_system              :: godot.time_get_time_dict_from_system
get_time_dict_from_unix_time           :: godot.time_get_time_dict_from_unix_time
get_time_string_from_system            :: godot.time_get_time_string_from_system
get_time_string_from_unix_time         :: godot.time_get_time_string_from_unix_time
get_time_zone_from_system              :: godot.time_get_time_zone_from_system
get_unix_time_from_datetime_dict       :: godot.time_get_unix_time_from_datetime_dict
get_unix_time_from_datetime_string     :: godot.time_get_unix_time_from_datetime_string
get_unix_time_from_system              :: godot.time_get_unix_time_from_system
