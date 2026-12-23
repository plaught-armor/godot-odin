#+build !linux
package transport

// The Udp backend is Linux's: it calls sendmmsg and recvmmsg as raw system calls. Elsewhere the
// package compiles, so code that imports it builds, but .Udp fails to open with an error. The
// .Ring backend works everywhere.

@(private)
Udp :: struct {
	rslot: int, // 0: no socket receives here (rx_truncated's log reads it)
}

local :: proc(t: ^Transport) -> Addr { return {} }
dial_addr :: proc(t: ^Transport, a: Addr) -> (to: Addr, ok: bool) { return a, true }
kernel_queue :: proc(t: ^Transport) -> (q: Kernel_Queue, ok: bool) { return {}, true }

@(private)
udp_open :: proc(t: ^Transport, cfg: Config, nrx: int) -> bool {
	logf(t.log, .Error, "wire: the .Udp backend is Linux only; the transport did not open")
	return false
}

@(private) udp_close :: proc(t: ^Transport) {}
@(private) udp_recv :: proc(t: ^Transport) -> int { return 0 }

@(private)
udp_send :: proc(t: ^Transport, dgs: []Datagram) -> int {
	tx_count(t, nil, len(dgs))
	return 0
}
