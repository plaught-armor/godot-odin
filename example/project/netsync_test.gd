extends SceneTree

# Runs Bag.netsync_check: godot/Netsync over package wire, on its in-process Ring link with loss,
# a 100k-case fuzz, messages and their edges over io_uring sockets, UDP over 127.0.0.1, and a
# predicting client. Every line of its verdict prints with a "netsync: " prefix; the first says PASS or FAIL.


func _initialize() -> void:
	var b: Bag = Bag.new()
	var verdict: String = b.netsync_check()
	print("netsync: " + verdict.replace("\n", "\nnetsync: "))
	quit()
