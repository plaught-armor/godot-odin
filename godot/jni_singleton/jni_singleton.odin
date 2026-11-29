// Short names for the JNISingleton procs of package godot: `jni_singleton.has_java_method(...)` is
// `godot.jni_singleton_has_java_method(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package jni_singleton

import "../../godot"

JNISingleton :: godot.JNISingleton

has_java_method :: godot.jni_singleton_has_java_method
