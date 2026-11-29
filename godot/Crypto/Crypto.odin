// Short names for the Crypto procs of package godot: `Crypto.constant_time_compare(...)` is
// `godot.crypto_constant_time_compare(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package Crypto

import "../../godot"

Crypto :: godot.Crypto

constant_time_compare            :: godot.crypto_constant_time_compare
decrypt                          :: godot.crypto_decrypt
encrypt                          :: godot.crypto_encrypt
generate_random_bytes            :: godot.crypto_generate_random_bytes
generate_rsa                     :: godot.crypto_generate_rsa
generate_self_signed_certificate :: godot.crypto_generate_self_signed_certificate
hmac_digest                      :: godot.crypto_hmac_digest
sign                             :: godot.crypto_sign
verify                           :: godot.crypto_verify
