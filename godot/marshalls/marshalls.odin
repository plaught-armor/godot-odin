// Short names for the Marshalls procs of package godot: `marshalls.base64_to_raw(...)` is
// `godot.marshalls_base64_to_raw(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package marshalls

import "../../godot"

Marshalls :: godot.Marshalls

singleton         :: godot.marshalls_singleton

base64_to_raw     :: godot.marshalls_base64_to_raw
base64_to_utf8    :: godot.marshalls_base64_to_utf8
base64_to_variant :: godot.marshalls_base64_to_variant
raw_to_base64     :: godot.marshalls_raw_to_base64
utf8_to_base64    :: godot.marshalls_utf8_to_base64
variant_to_base64 :: godot.marshalls_variant_to_base64
