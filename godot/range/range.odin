// Short names for the Range procs of package godot: `range.get_as_ratio(...)` is
// `godot.range_get_as_ratio(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package range

import "../../godot"

Range :: godot.Range

get_as_ratio            :: godot.range_get_as_ratio
get_max                 :: godot.range_get_max
get_min                 :: godot.range_get_min
get_page                :: godot.range_get_page
get_step                :: godot.range_get_step
get_value               :: godot.range_get_value
is_greater_allowed      :: godot.range_is_greater_allowed
is_lesser_allowed       :: godot.range_is_lesser_allowed
is_ratio_exp            :: godot.range_is_ratio_exp
is_using_rounded_values :: godot.range_is_using_rounded_values
set_allow_greater       :: godot.range_set_allow_greater
set_allow_lesser        :: godot.range_set_allow_lesser
set_as_ratio            :: godot.range_set_as_ratio
set_exp_ratio           :: godot.range_set_exp_ratio
set_max                 :: godot.range_set_max
set_min                 :: godot.range_set_min
set_page                :: godot.range_set_page
set_step                :: godot.range_set_step
set_use_rounded_values  :: godot.range_set_use_rounded_values
set_value               :: godot.range_set_value
set_value_no_signal     :: godot.range_set_value_no_signal
share                   :: godot.range_share
signal_changed          :: godot.range_signal_changed
signal_value_changed    :: godot.range_signal_value_changed
unshare                 :: godot.range_unshare
