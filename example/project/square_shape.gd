extends AbstractShape

# A script that extends the abstract AbstractShape and gives its `_area`, as a GDScript class
# extends an `@abstract` one.


func _area() -> float:
	return side * side
