#+build !linux
package transport

// io_uring is Linux's: elsewhere .Uring opens as .Udp, with the error the Linux backend logs for a
// kernel without it.

@(private)
Uring :: struct {}

@(private)
uring_open :: proc(t: ^Transport, cfg: Config, nrx: int) -> bool {
	logf(t.log, .Error, "wire: io_uring setup step Setup failed (no io_uring on this OS); the transport uses the .Udp backend")
	t.backend = .Udp
	return udp_open(t, cfg, nrx)
}

@(private) uring_close :: proc(t: ^Transport) {}
@(private) uring_recv :: proc(t: ^Transport) -> int { return 0 }
@(private) uring_recv_done :: proc(t: ^Transport) {}
@(private) uring_send :: proc(t: ^Transport, dgs: []Datagram) -> int { return 0 }
