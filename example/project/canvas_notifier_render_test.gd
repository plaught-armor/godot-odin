extends SceneTree

# Bag.canvas_notifier_place's canvas item visibility notifiers against the callbacks they call, on
# a real renderer. example/build.sh runs it once per rendering method when a display is there. A
# 640 by 480 view shows a canvas holding four items that draw nothing. Items 0, 2 and 3 stand in
# the view and item 1 out of it, at x = 1000.
# - By frame ENTERED, the three in view must each have called their enter callback once, and none
#   its exit callback.
# - Bag.canvas_notifier_hide then takes item 2's notifier away and moves items 2 and 3 out of the
#   view. By frame LEFT, item 3 alone must have called its exit callback, once, and no enter
#   callback again.

const Verdict: GDScript = preload("res://render_verdict.gd")

const ENTERED: int = 5
const LEFT: int = 10
# Each item's enters, then its exits, at each check.
const WANT_ENTERED: Array[int] = [1, 0, 1, 1, 0, 0, 0, 0]
const WANT_LEFT: Array[int] = [1, 0, 1, 1, 0, 0, 0, 1]
var b: Bag
var frames: int = 0
var bad: int = 0


func _initialize() -> void:
	b = Bag.new()
	var v: SubViewport = SubViewport.new()
	v.size = Vector2i(640, 480)
	v.world_2d = World2D.new()
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(v)
	b.canvas_notifier_place(v.world_2d.canvas)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == ENTERED:
		bad += _check("after placing", WANT_ENTERED)
		b.canvas_notifier_hide()
		return false
	if frames < LEFT:
		return false
	bad += _check("after hiding items 2 and 3", WANT_LEFT)
	b.canvas_notifier_done()
	Verdict.report("canvas notifier", bad)
	return true


# 0 if the items' calls match `want`, else 1, printing them under `when`.
func _check(when: String, want: Array[int]) -> int:
	var got: PackedInt64Array = b.visibility_notifier_counts()
	for i: int in want.size():
		if got[i] != want[i]:
			print("FAIL: ", when, " the items called back ", got, " for ", want)
			return 1
	return 0
