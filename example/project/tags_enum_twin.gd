extends Node

# The fields of Tagged with an enum hint on a StringName, as a script exports them. 4.7's
# @export_enum takes no StringName and the parser refuses the script, so tags_test.gd loads this
# only on 4.8 and later.
@export_enum("Red", "Green") var picks: Array[StringName] = []
@export_enum("Red", "Green") var pick: StringName = &""
