// Short names for the OptimizedTranslation procs of package godot: `optimized_translation.generate(...)` is
// `godot.optimized_translation_generate(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package optimized_translation

import "../../godot"

OptimizedTranslation :: godot.OptimizedTranslation

generate :: godot.optimized_translation_generate
