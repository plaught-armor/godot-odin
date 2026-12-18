// A starter extension: one class, Counter, a Node that counts the frames it has processed.
// Rename the package, the entry point and the class as you like. If you rename the entry
// point, change entry_symbol in extension.gdextension to match.
package extension

import gde "../addons/godot_odin/gdextension"
import "../addons/godot_odin/godot"

@(export, link_name = "extension_init")
extension_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register)
}

// Counts the frames it has processed.
Counter :: struct {
	frames: i64,
}

register :: proc() {
	c := godot.class(Counter, "Counter", "Node")
	godot.fields(c, &Counter{})
	godot.override_node_process(c, process)
}

process :: proc(self: ^Counter, delta: f64) {
	self.frames += 1
}
