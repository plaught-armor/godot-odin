// Short names for the GLTFDocument procs of package godot: `gltf_document.append_from_buffer(...)` is
// `godot.gltf_document_append_from_buffer(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gltf_document

import "../../godot"

GLTFDocument :: godot.GLTFDocument

append_from_buffer                 :: godot.gltf_document_append_from_buffer
append_from_file                   :: godot.gltf_document_append_from_file
append_from_scene                  :: godot.gltf_document_append_from_scene
export_object_model_property       :: godot.gltf_document_export_object_model_property
generate_buffer                    :: godot.gltf_document_generate_buffer
generate_scene                     :: godot.gltf_document_generate_scene
get_fallback_image_format          :: godot.gltf_document_get_fallback_image_format
get_fallback_image_quality         :: godot.gltf_document_get_fallback_image_quality
get_image_format                   :: godot.gltf_document_get_image_format
get_lossy_quality                  :: godot.gltf_document_get_lossy_quality
get_root_node_mode                 :: godot.gltf_document_get_root_node_mode
get_supported_gltf_extensions      :: godot.gltf_document_get_supported_gltf_extensions
get_texture_map_mode               :: godot.gltf_document_get_texture_map_mode
get_visibility_mode                :: godot.gltf_document_get_visibility_mode
import_object_model_property       :: godot.gltf_document_import_object_model_property
register_gltf_document_extension   :: godot.gltf_document_register_gltf_document_extension
set_fallback_image_format          :: godot.gltf_document_set_fallback_image_format
set_fallback_image_quality         :: godot.gltf_document_set_fallback_image_quality
set_image_format                   :: godot.gltf_document_set_image_format
set_lossy_quality                  :: godot.gltf_document_set_lossy_quality
set_root_node_mode                 :: godot.gltf_document_set_root_node_mode
set_texture_map_mode               :: godot.gltf_document_set_texture_map_mode
set_visibility_mode                :: godot.gltf_document_set_visibility_mode
unregister_gltf_document_extension :: godot.gltf_document_unregister_gltf_document_extension
write_to_filesystem                :: godot.gltf_document_write_to_filesystem
