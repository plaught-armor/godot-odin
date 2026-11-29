// Short names for the CryptoKey procs of package godot: `crypto_key.is_public_only(...)` is
// `godot.crypto_key_is_public_only(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package crypto_key

import "../../godot"

CryptoKey :: godot.CryptoKey

is_public_only   :: godot.crypto_key_is_public_only
load             :: godot.crypto_key_load
load_from_string :: godot.crypto_key_load_from_string
save             :: godot.crypto_key_save
save_to_string   :: godot.crypto_key_save_to_string
