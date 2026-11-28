extends RefCounted

# The verdict line every readback render test ends on, which example/build.sh greps. A window that
# does not draw, minimized or on a display gone to sleep, still runs the scene tree's frames, so a
# test's checks would read a frame left from before it stopped drawing and fail, or pass, on it;
# the drawn-frame count gives that away, and the verdict fails on it loudly.


# Prints "`name` render: PASS" when `bad` checks failed and the window drew at least half the
# frames the scene tree processed, else a FAIL line saying why and "`name` render: FAIL".
static func report(name: String, bad: int) -> void:
	var drawn: int = Engine.get_frames_drawn()
	var processed: int = Engine.get_process_frames()
	if drawn * 2 < processed:
		print(
			(
				"FAIL: the window drew %d frames of the %d processed: it is minimized or its display is asleep"
				% [drawn, processed]
			)
		)
		bad += 1
	print(name, " render: ", "PASS" if bad == 0 else "FAIL")
