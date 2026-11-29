// Short names for the JavaObject procs of package godot: `java_object.get_java_class(...)` is
// `godot.java_object_get_java_class(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package java_object

import "../../godot"

JavaObject :: godot.JavaObject

get_java_class  :: godot.java_object_get_java_class
has_java_method :: godot.java_object_has_java_method
