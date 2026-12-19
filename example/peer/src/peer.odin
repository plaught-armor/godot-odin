// A second extension library, loaded at run time by parent_test.gd only: its one class is the
// parent the example library's OdinPeerChild is refused for, as an extension class of another
// library. Built twice, as `PEER` 1 and 2, so the test loads two Odin libraries after start.
package peer

import gde "../../../gdextension"
import "../../../godot"

PEER :: #config(PEER, 1)
ENTRY :: "peer_init" when PEER == 1 else "peer2_init"
CLASS :: "PeerParent" when PEER == 1 else "PeerParent2"

@(export, link_name = ENTRY)
peer_init :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
	return godot.entry(gpa, lib, init, register)
}

Peer_Parent :: struct {
	n: i64,
}

register :: proc() {
	godot.class(Peer_Parent, CLASS, "RefCounted")
}
