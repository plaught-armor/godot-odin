extends RefCounted

# Vector2.inverse, new in 4.8, in a script of its own: 4.7 cannot parse a call to it, so test.gd
# loads this only on engines that have it.


static func of(v: Vector2) -> Vector2:
	return v.inverse()
