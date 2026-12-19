extends SceneTree

# Runs Bag.netsync_check: godot/netsync.odin over a link sim, a 100k-case fuzz and a real ENet
# loopback. Every line of its verdict prints with a "netsync: " prefix; the first says PASS or FAIL.


func _initialize() -> void:
	var b: Bag = Bag.new()
	var verdict: String = b.netsync_check()
	print("netsync: " + verdict.replace("\n", "\nnetsync: "))
	quit()
