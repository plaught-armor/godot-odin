// Short names for the JavaClassWrapper procs of package godot: `JavaClassWrapper.create_proxy(...)` is
// `godot.java_class_wrapper_create_proxy(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package JavaClassWrapper

import "../../godot"

JavaClassWrapper :: godot.JavaClassWrapper

singleton           :: godot.java_class_wrapper_singleton

create_proxy        :: godot.java_class_wrapper_create_proxy
create_sam_callback :: godot.java_class_wrapper_create_sam_callback
get_exception       :: godot.java_class_wrapper_get_exception
wrap                :: godot.java_class_wrapper_wrap
