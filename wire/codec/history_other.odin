#+build !linux
package codec

import "../transport"

// Only Linux takes the advice (history_linux.odin); elsewhere the arena keeps the default pages.
arena_no_huge_pages :: proc(arena: []u8, log: transport.Log_Proc) -> (advised: bool) {
	return false
}
