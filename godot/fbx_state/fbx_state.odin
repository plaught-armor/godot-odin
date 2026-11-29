// Short names for the FBXState procs of package godot: `fbx_state.get_allow_geometry_helper_nodes(...)` is
// `godot.fbx_state_get_allow_geometry_helper_nodes(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package fbx_state

import "../../godot"

FBXState :: godot.FBXState

get_allow_geometry_helper_nodes :: godot.fbx_state_get_allow_geometry_helper_nodes
set_allow_geometry_helper_nodes :: godot.fbx_state_set_allow_geometry_helper_nodes
