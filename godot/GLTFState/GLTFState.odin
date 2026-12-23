// Short names for the GLTFState procs of package godot: `GLTFState.add_used_extension(...)` is
// `godot.gltf_state_add_used_extension(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package GLTFState

import "../../godot"

GLTFState :: godot.GLTFState

HANDLE_BINARY_DISCARD_TEXTURES      :: godot.GLTFState_HANDLE_BINARY_DISCARD_TEXTURES
HANDLE_BINARY_EXTRACT_TEXTURES      :: godot.GLTFState_HANDLE_BINARY_EXTRACT_TEXTURES
HANDLE_BINARY_EMBED_AS_BASISU       :: godot.GLTFState_HANDLE_BINARY_EMBED_AS_BASISU
HANDLE_BINARY_EMBED_AS_UNCOMPRESSED :: godot.GLTFState_HANDLE_BINARY_EMBED_AS_UNCOMPRESSED

add_used_extension           :: godot.gltf_state_add_used_extension
append_data_to_buffers       :: godot.gltf_state_append_data_to_buffers
append_gltf_node             :: godot.gltf_state_append_gltf_node
get_accessors                :: godot.gltf_state_get_accessors
get_additional_data          :: godot.gltf_state_get_additional_data
get_animation_player         :: godot.gltf_state_get_animation_player
get_animation_players_count  :: godot.gltf_state_get_animation_players_count
get_animations               :: godot.gltf_state_get_animations
get_bake_fps                 :: godot.gltf_state_get_bake_fps
get_base_path                :: godot.gltf_state_get_base_path
get_buffer_views             :: godot.gltf_state_get_buffer_views
get_buffers                  :: godot.gltf_state_get_buffers
get_cameras                  :: godot.gltf_state_get_cameras
get_copyright                :: godot.gltf_state_get_copyright
get_create_animations        :: godot.gltf_state_get_create_animations
get_filename                 :: godot.gltf_state_get_filename
get_glb_data                 :: godot.gltf_state_get_glb_data
get_handle_binary_image      :: godot.gltf_state_get_handle_binary_image
get_handle_binary_image_mode :: godot.gltf_state_get_handle_binary_image_mode
get_images                   :: godot.gltf_state_get_images
get_import_as_skeleton_bones :: godot.gltf_state_get_import_as_skeleton_bones
get_json                     :: godot.gltf_state_get_json
get_lights                   :: godot.gltf_state_get_lights
get_major_version            :: godot.gltf_state_get_major_version
get_materials                :: godot.gltf_state_get_materials
get_meshes                   :: godot.gltf_state_get_meshes
get_minor_version            :: godot.gltf_state_get_minor_version
get_node_index               :: godot.gltf_state_get_node_index
get_nodes                    :: godot.gltf_state_get_nodes
get_root_nodes               :: godot.gltf_state_get_root_nodes
get_scene_name               :: godot.gltf_state_get_scene_name
get_scene_node               :: godot.gltf_state_get_scene_node
get_skeletons                :: godot.gltf_state_get_skeletons
get_skins                    :: godot.gltf_state_get_skins
get_texture_samplers         :: godot.gltf_state_get_texture_samplers
get_textures                 :: godot.gltf_state_get_textures
get_unique_animation_names   :: godot.gltf_state_get_unique_animation_names
get_unique_names             :: godot.gltf_state_get_unique_names
get_use_named_skin_binds     :: godot.gltf_state_get_use_named_skin_binds
set_accessors                :: godot.gltf_state_set_accessors
set_additional_data          :: godot.gltf_state_set_additional_data
set_animations               :: godot.gltf_state_set_animations
set_bake_fps                 :: godot.gltf_state_set_bake_fps
set_base_path                :: godot.gltf_state_set_base_path
set_buffer_views             :: godot.gltf_state_set_buffer_views
set_buffers                  :: godot.gltf_state_set_buffers
set_cameras                  :: godot.gltf_state_set_cameras
set_copyright                :: godot.gltf_state_set_copyright
set_create_animations        :: godot.gltf_state_set_create_animations
set_filename                 :: godot.gltf_state_set_filename
set_glb_data                 :: godot.gltf_state_set_glb_data
set_handle_binary_image      :: godot.gltf_state_set_handle_binary_image
set_handle_binary_image_mode :: godot.gltf_state_set_handle_binary_image_mode
set_images                   :: godot.gltf_state_set_images
set_import_as_skeleton_bones :: godot.gltf_state_set_import_as_skeleton_bones
set_json                     :: godot.gltf_state_set_json
set_lights                   :: godot.gltf_state_set_lights
set_major_version            :: godot.gltf_state_set_major_version
set_materials                :: godot.gltf_state_set_materials
set_meshes                   :: godot.gltf_state_set_meshes
set_minor_version            :: godot.gltf_state_set_minor_version
set_nodes                    :: godot.gltf_state_set_nodes
set_root_nodes               :: godot.gltf_state_set_root_nodes
set_scene_name               :: godot.gltf_state_set_scene_name
set_skeletons                :: godot.gltf_state_set_skeletons
set_skins                    :: godot.gltf_state_set_skins
set_texture_samplers         :: godot.gltf_state_set_texture_samplers
set_textures                 :: godot.gltf_state_set_textures
set_unique_animation_names   :: godot.gltf_state_set_unique_animation_names
set_unique_names             :: godot.gltf_state_set_unique_names
set_use_named_skin_binds     :: godot.gltf_state_set_use_named_skin_binds
