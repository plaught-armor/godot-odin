// Short names for the EditorFeatureProfile procs of package godot: `editor_feature_profile.get_feature_name(...)` is
// `godot.editor_feature_profile_get_feature_name(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package editor_feature_profile

import "../../godot"

EditorFeatureProfile :: godot.EditorFeatureProfile

get_feature_name           :: godot.editor_feature_profile_get_feature_name
is_class_disabled          :: godot.editor_feature_profile_is_class_disabled
is_class_editor_disabled   :: godot.editor_feature_profile_is_class_editor_disabled
is_class_property_disabled :: godot.editor_feature_profile_is_class_property_disabled
is_feature_disabled        :: godot.editor_feature_profile_is_feature_disabled
load_from_file             :: godot.editor_feature_profile_load_from_file
save_to_file               :: godot.editor_feature_profile_save_to_file
set_disable_class          :: godot.editor_feature_profile_set_disable_class
set_disable_class_editor   :: godot.editor_feature_profile_set_disable_class_editor
set_disable_class_property :: godot.editor_feature_profile_set_disable_class_property
set_disable_feature        :: godot.editor_feature_profile_set_disable_feature
