#+build !linux
package transport

// io_uring is Linux's, and so is the .Udp backend a Linux kernel without io_uring falls back to:
// elsewhere .Uring fails to open with an error.

@(private)
Uring :: struct {}

@(private)
uring_open :: proc(t: ^Transport, cfg: Config, nrx: int) -> bool {
	logf(t.log, .Error, "wire: the .Uring backend is Linux only; the transport did not open")
	return false
}

@(private) uring_close :: proc(t: ^Transport) {}
@(private) uring_recv :: proc(t: ^Transport) -> int { return 0 }
@(private) uring_recv_done :: proc(t: ^Transport) {}
@(private) thread_ok :: proc(t: ^Transport) -> bool { return true }
