extends SceneTree

# Bag.visibility_notifier_place's bare visibility notifiers against the callbacks they call, on a
# real renderer. example/build.sh runs it once per rendering method when a display is there. An
# orthographic camera looks down on x = -13 to 13. Notifiers 0, 2 and 3 stand in its view and
# notifier 1 out of it, at x = 50.
# - By frame ENTERED, the three in view must each have called their enter callback once, and
#   none its exit callback.
# - Bag.visibility_notifier_hide then moves notifier 3 out of the view. By frame LEFT, it alone
#   must have called its exit callback, once, and no enter callback again.

const Verdict: GDScript = preload("res://render_verdict.gd")

const ENTERED: int = 5
const LEFT: int = 10
# Each notifier's enters, then its exits, at each check.
const WANT_ENTERED: Array[int] = [1, 0, 1, 1, 0, 0, 0, 0]
const WANT_LEFT: Array[int] = [1, 0, 1, 1, 0, 0, 0, 1]
var b: Bag
var frames: int = 0
var bad: int = 0


func _initialize() -> void:
	b = Bag.new()
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_3d = World3D.new()
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam: Camera3D = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 20.0
	cam.look_at_from_position(Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -1))
	v.add_child(cam)
	get_root().add_child(v)
	b.visibility_notifier_place(v.world_3d.scenario)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == ENTERED:
		bad += _check("after placing", WANT_ENTERED)
		b.visibility_notifier_hide()
		return false
	if frames < LEFT:
		return false
	bad += _check("after hiding notifier 3", WANT_LEFT)
	b.visibility_notifier_done()
	Verdict.report("visibility notifier", bad)
	return true


# 0 if the notifiers' calls match `want`, else 1, printing them under `when`.
func _check(when: String, want: Array[int]) -> int:
	var got: PackedInt64Array = b.visibility_notifier_counts()
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: ", when, " the notifiers called back ", got, " for ", want)
			return 1
	return 0
