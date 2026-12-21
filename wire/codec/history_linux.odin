#+build linux
package codec

import "core:sys/linux"
import "../transport"

// Advises the kernel to map arena in 4 KiB pages, never huge ones. The advice goes only on the
// whole pages inside arena, so it never reaches a neighbor's. advised is false, and no call is
// made, when arena holds no whole page. EINVAL is a kernel built without transparent huge pages:
// nothing to advise. Any other error is logged.
arena_no_huge_pages :: proc(arena: []u8, log: transport.Log_Proc) -> (advised: bool) {
	lo := (uintptr(raw_data(arena)) + 4095) &~ 4095
	hi := (uintptr(raw_data(arena)) + uintptr(len(arena))) &~ 4095
	if hi <= lo { return false }
	assert(hi > lo, "madvise length would wrap")
	if err := linux.madvise(rawptr(lo), uint(hi - lo), .NOHUGEPAGE); err != .NONE && err != .EINVAL {
		transport.logf(log, .Error, "wire: codec: madvise(MADV_NOHUGEPAGE) on a history arena failed: %v", err)
	}
	return true
}
