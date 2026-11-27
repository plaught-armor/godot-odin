"""Run by example/build.sh as `gdb -batch -x pretty_gdb.py --args godot ... -s pretty_test.gd`:
breaks in the Bag methods pretty_test.gd calls, and writes each argument as tools/godot_pretty.py
shows it, one line each, to the file PRETTY_OUT names."""

import os

import gdb

# The procs and the arguments shown for each.
SHOWN = {
	"example::bag_set": ["name", "*value"],
	"example::bag_total": ["xs"],
	"example::bag_vowels": ["s"],
	"example::bag_second": ["xs"],
	"example::bag_key_count": ["d"],
}
# More stops than pretty_test.gd makes; more lines stepped than a proc's argument copy takes.
MAX_STOPS = 64
MAX_STEPS = 4

here = os.path.dirname(os.path.abspath(__file__))
gdb.execute("source " + os.path.join(here, "..", "tools", "godot_pretty.py"))
gdb.execute("set pagination off")
gdb.execute("set debuginfod enabled off")
gdb.execute("set breakpoint pending on")
for proc in SHOWN:
	gdb.execute("break " + proc, to_string=True)

lines = []
gdb.execute("run", to_string=True)
for _ in range(MAX_STOPS):
	if gdb.selected_inferior().pid == 0:
		break
	frame = gdb.selected_frame()
	name = frame.name()
	if name not in SHOWN:
		raise gdb.GdbError("stopped in %s, not a Bag method" % name)
	# The breakpoint lands before the proc stores its arguments, and `x := x` hides an argument
	# behind a copy made on the next line: step past both.
	start = frame.function().line
	for _ in range(MAX_STEPS):
		if gdb.selected_frame().find_sal().line > start + 1:
			break
		gdb.execute("next", to_string=True)
	for arg in SHOWN[name]:
		lines.append("%s %s = %s" % (name, arg, gdb.parse_and_eval(arg).format_string()))
	gdb.execute("continue", to_string=True)
else:
	raise gdb.GdbError("more than %d stops" % MAX_STOPS)

with open(os.environ["PRETTY_OUT"], "w") as out:
	out.write("\n".join(lines) + "\n")
