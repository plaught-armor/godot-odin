// Short names for the X509Certificate procs of package godot: `x509_certificate.load(...)` is
// `godot.x509_certificate_load(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package x509_certificate

import "../../godot"

X509Certificate :: godot.X509Certificate

load             :: godot.x509_certificate_load
load_from_string :: godot.x509_certificate_load_from_string
save             :: godot.x509_certificate_save
save_to_string   :: godot.x509_certificate_save_to_string
