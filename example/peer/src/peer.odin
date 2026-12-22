// A second extension library, loaded at run time by parent_test.gd only: its one class is the
// parent the example library's OdinPeerChild is refused for, as an extension class of another
// library. Built twice, as `PEER` 1 and 2, so the test loads two Odin libraries after start.
// crash_test.gd loads both too, and unloads one to see what is left of the others' fatal-signal
// reports.
package peer

import "base:intrinsics"
import "core:sys/posix"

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
	b := godot.class(Peer_Parent, CLASS, "RefCounted")
	godot.method(b, "misuse_null", peer_misuse_null)
	godot.method(b, "misuse_heap", peer_misuse_heap)
	godot.method(b, "take_signal", peer_take_signal)
	// For csharp_editor_test.gd: the class that tells a .NET build from the others.
	when PEER == 1 {
		if posix.getenv("PEER_CSHARP") != nil { godot.class(Peer_CSharp, "CSharpScript", "RefCounted") }
	}
}

Peer_CSharp :: struct {}

// Writes through a null pointer in this library.
peer_misuse_null :: proc(self: ^Peer_Parent) {
	p: ^i64
	intrinsics.volatile_store(p, 1)
}

// Breaks the heap, as the example's `bag_misuse_heap` does: the next allocation faults inside `malloc`.
peer_misuse_heap :: proc(self: ^Peer_Parent) {
	freed := make([]u8, 5000)
	guard := make([]u8, 5000)
	links := ([^]u64)(raw_data(freed))
	delete(freed)
	intrinsics.volatile_store(&links[0], 0x4141414141414141)
	intrinsics.volatile_store(&links[1], 0x4141414141414141)
	next := make([]u8, 9000)
	delete(next)
	delete(guard)
}

taken: posix.sigaction_t

// Takes SIGSEGV with a handler the fatal-signal report knows nothing of, as a library in another
// language does: it keeps the action it replaced and puts it back at a fault.
peer_take_signal :: proc(self: ^Peer_Parent) {
	act := posix.sigaction_t{sa_flags = {.SIGINFO, .ONSTACK}}
	act.sa_sigaction = proc "c" (sig: posix.Signal, info: ^posix.siginfo_t, uctx: rawptr) {
		posix.sigaction(sig, &taken, nil)
	}
	posix.sigemptyset(&act.sa_mask)
	posix.sigaction(.SIGSEGV, &act, &taken)
}
