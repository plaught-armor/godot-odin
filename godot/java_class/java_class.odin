// Short names for the JavaClass procs of package godot: `java_class.get_java_class_name(...)` is
// `godot.java_class_get_java_class_name(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package java_class

import "../../godot"

JavaClass :: godot.JavaClass

get_java_class_name   :: godot.java_class_get_java_class_name
get_java_method_list  :: godot.java_class_get_java_method_list
get_java_parent_class :: godot.java_class_get_java_parent_class
has_java_method       :: godot.java_class_has_java_method
