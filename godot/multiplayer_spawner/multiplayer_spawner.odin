// Short names for the MultiplayerSpawner procs of package godot: `multiplayer_spawner.add_spawnable_scene(...)` is
// `godot.multiplayer_spawner_add_spawnable_scene(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package multiplayer_spawner

import "../../godot"

MultiplayerSpawner :: godot.MultiplayerSpawner

add_spawnable_scene       :: godot.multiplayer_spawner_add_spawnable_scene
clear_spawnable_scenes    :: godot.multiplayer_spawner_clear_spawnable_scenes
get_spawn_function        :: godot.multiplayer_spawner_get_spawn_function
get_spawn_limit           :: godot.multiplayer_spawner_get_spawn_limit
get_spawn_path            :: godot.multiplayer_spawner_get_spawn_path
get_spawnable_scene       :: godot.multiplayer_spawner_get_spawnable_scene
get_spawnable_scene_count :: godot.multiplayer_spawner_get_spawnable_scene_count
set_spawn_function        :: godot.multiplayer_spawner_set_spawn_function
set_spawn_limit           :: godot.multiplayer_spawner_set_spawn_limit
set_spawn_path            :: godot.multiplayer_spawner_set_spawn_path
signal_despawned          :: godot.multiplayer_spawner_signal_despawned
signal_spawned            :: godot.multiplayer_spawner_signal_spawned
spawn                     :: godot.multiplayer_spawner_spawn
