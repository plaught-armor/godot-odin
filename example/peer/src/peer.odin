// A second extension library, loaded at run time by parent_test.gd only: its one class is the
// parent the example library's OdinChild is refused for, as an extension class of another library.
package peer

import gde "../../../gdextension"
import "../../../godot"

@(export, link_name = "peer_init")
peer_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register)
}

Peer_Parent :: struct {
	n: i64,
}

register :: proc() {
	godot.class(Peer_Parent, "PeerParent", "RefCounted")
}
