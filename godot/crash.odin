#+build linux
// Fatal-signal report: this library's frames with their Odin file and line. Hand-written.
//
// The engine's crash handler names this library's frames, such as `example::bump_from_task+0x6b`,
// but runs addr2line only on its own executable, so it gives no file or line for them. The handler
// here runs first: it unwinds, prints this library's frames through addr2line, then puts back the
// handlers it replaced and returns. The fault happens again and reaches the engine's handler, which
// prints its report as before. A failed `assert`, a `panic` and a failed bounds check all end in a
// trap, so they report here too.
package godot

import "base:intrinsics"
import "core:sys/posix"

@(private = "file")
Dl_info :: struct {
	fname: cstring,
	fbase: rawptr,
	sname: cstring,
	saddr: rawptr,
}

foreign import libc "system:c"

@(private = "file")
foreign libc {
	dladdr :: proc "c" (addr: rawptr, info: ^Dl_info) -> i32 ---
	backtrace :: proc "c" (buffer: [^]rawptr, size: i32) -> i32 ---
}

@(private = "file")
CRASH_SIGNALS :: [4]posix.Signal{.SIGSEGV, .SIGBUS, .SIGILL, .SIGFPE}
@(private = "file")
CRASH_FRAMES :: 64

@(private = "file")
crash_previous: [len(CRASH_SIGNALS)]posix.sigaction_t
@(private = "file")
crash_installed: bool
// Set by the first thread that reports; a second fault, on any thread, does not report again.
@(private = "file")
crash_busy: i32
// This library's path, NUL-terminated, and its load address, found at install: the handler may not
// allocate or call the engine.
@(private = "file")
crash_lib: [4096]byte
@(private = "file")
crash_base: uintptr
// An alternate stack for the thread that installs the handler, so a stack overflow there reports.
@(private = "file")
crash_stack: [posix.SIGSTKSZ]byte
@(private = "file")
crash_own_stack: bool

// Installs the handler, at scene level. Logs an engine error and installs nothing when it cannot
// find this library's path or a signal will not take the handler.
crash_report_install :: proc() {
	info: Dl_info
	if dladdr(rawptr(crash_report_install), &info) == 0 || info.fname == nil {
		error("the fatal-signal report is off: dladdr does not find this library")
		return
	}
	path := string(info.fname)
	if len(path) >= len(crash_lib) {
		error("the fatal-signal report is off: this library's path is longer than %d bytes", len(crash_lib) - 1)
		return
	}
	copy(crash_lib[:], path)
	crash_lib[len(path)] = 0
	crash_base = uintptr(info.fbase)
	old: posix.stack_t
	if posix.sigaltstack(nil, &old) == .OK && .DISABLE in old.ss_flags {
		stack := posix.stack_t{ss_sp = &crash_stack[0], ss_size = len(crash_stack)}
		crash_own_stack = posix.sigaltstack(&stack, nil) == .OK
	}
	for sig, i in CRASH_SIGNALS {
		act := posix.sigaction_t{sa_flags = {.SIGINFO, .ONSTACK}}
		act.sa_sigaction = crash_handler
		posix.sigemptyset(&act.sa_mask)
		if posix.sigaction(sig, &act, &crash_previous[i]) != .OK {
			for done, j in CRASH_SIGNALS {
				if j == i { break }
				posix.sigaction(done, &crash_previous[j], nil)
			}
			error("the fatal-signal report is off: sigaction refused signal %v", sig)
			return
		}
	}
	crash_installed = true
}

// Puts back the handlers and the alternate stack the install replaced, before the library unloads.
crash_report_uninstall :: proc "contextless" () {
	crash_restore()
	if crash_own_stack {
		stack := posix.stack_t{ss_flags = {.DISABLE}}
		posix.sigaltstack(&stack, nil)
		crash_own_stack = false
	}
}

@(private = "file")
crash_restore :: proc "contextless" () {
	if !crash_installed { return }
	for sig, i in CRASH_SIGNALS { posix.sigaction(sig, &crash_previous[i], nil) }
	crash_installed = false
}

@(private = "file")
crash_handler :: proc "c" (sig: posix.Signal, info: ^posix.siginfo_t, uctx: rawptr) {
	// The replaced handlers go back first: the fault, when it happens again on return, reaches them,
	// and so does a fault inside this report.
	crash_restore()
	if intrinsics.atomic_exchange(&crash_busy, 1) == 0 { crash_report(sig, uctx) }
	// A signal sent by kill or raise has no fault to repeat on return, so it is raised again. On
	// Linux, si_code is the third int of siginfo_t, and is 0 or less for such a signal.
	if (^i32)(uintptr(info) + 8)^ <= 0 { posix.raise(sig) }
}

@(private = "file")
crash_report :: proc "contextless" (sig: posix.Signal, uctx: rawptr) {
	frames: [CRASH_FRAMES]rawptr
	n := backtrace(&frames[0], CRASH_FRAMES)
	// The faulting instruction, from the signal's ucontext: x86_64 keeps RIP at gregs[16], and gregs
	// starts 40 bytes in, after uc_flags, uc_link and uc_stack. Every other frame is a return address,
	// and its line is the call's, the byte before it.
	pc: uintptr
	when ODIN_ARCH == .amd64 {
		if uctx != nil { pc = (^uintptr)(uintptr(uctx) + 40 + 16 * 8)^ }
	}
	texts: [CRASH_FRAMES][19]byte
	args: [CRASH_FRAMES + 8]cstring
	argc := 0
	for a in ([]cstring{"addr2line", "-a", "-f", "-i", "-p", "-e", cstring(&crash_lib[0])}) {
		args[argc] = a
		argc += 1
	}
	// Frames above the fault are this handler's and the signal trampoline's.
	first := 0
	for f, i in frames[:max(n, 0)] {
		if pc != 0 && uintptr(f) == pc {
			first = i
			break
		}
	}
	count := 0
	for f in frames[first:max(n, 0)] {
		info: Dl_info
		if dladdr(f, &info) == 0 || uintptr(info.fbase) != crash_base { continue }
		at := uintptr(f)
		if at != pc { at -= 1 }
		crash_hex(&texts[count], at - crash_base)
		args[argc] = cstring(&texts[count][0])
		argc += 1
		count += 1
	}
	if count == 0 { return }
	crash_write("\nodin: fatal signal ")
	crash_write(crash_signal_name(sig))
	crash_write(", this library's frames, innermost first, as offsets in ")
	crash_write(string(cstring(&crash_lib[0])))
	crash_write(":\n")
	// addr2line writes to stdout; the report goes where the engine's goes, stderr.
	saved := posix.dup(1)
	posix.dup2(2, 1)
	pid: posix.pid_t
	if posix.posix_spawnp(&pid, "addr2line", nil, nil, &args[0], posix.environ) == .NONE {
		status: i32
		posix.waitpid(pid, &status, {})
	} else {
		crash_write("odin: addr2line did not run, so the frames have no file and line\n")
	}
	if saved >= 0 {
		posix.dup2(saved, 1)
		posix.close(saved)
	}
}

@(private = "file")
crash_signal_name :: proc "contextless" (sig: posix.Signal) -> string {
	#partial switch sig {
	case .SIGSEGV: return "SIGSEGV"
	case .SIGBUS: return "SIGBUS"
	case .SIGILL: return "SIGILL, which a failed assert, panic or bounds check raises"
	case .SIGFPE: return "SIGFPE"
	}
	return "?"
}

// Writes `v` as "0x" and 16 hex digits, NUL-terminated.
@(private = "file")
crash_hex :: proc "contextless" (out: ^[19]byte, v: uintptr) {
	digits := "0123456789abcdef"
	out[0], out[1] = '0', 'x'
	for i in 0 ..< 16 { out[17 - i] = digits[(v >> (uint(i) * 4)) & 0xf] }
	out[18] = 0
}

@(private = "file")
crash_write :: proc "contextless" (s: string) {
	posix.write(2, raw_data(s), len(s))
}
