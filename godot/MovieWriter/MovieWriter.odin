// Short names for the MovieWriter procs of package godot: `MovieWriter.add_writer(...)` is
// `godot.movie_writer_add_writer(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package MovieWriter

import "../../godot"

MovieWriter :: godot.MovieWriter

add_writer :: godot.movie_writer_add_writer
