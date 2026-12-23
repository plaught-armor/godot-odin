#+build linux
// Fatal-signal report: this library's frames with their Odin file and line. Hand-written.
//
// The engine's crash handler names this library's frames, such as `example::bump_from_task+0x6b`,
// but runs addr2line only on its own executable, so it gives no file or line for them. The handler
// here runs first: it unwinds, prints this library's frames with the file and line its own reader of
// the library's symbol and DWARF line tables finds (crash_lines.odin), then puts back the handlers it
// replaced and returns. The fault happens again and reaches the engine's handler, which prints its
// report as before. A failed `assert`, a `panic` and a failed bounds check all end in a
// trap, so they report here too.
//
// The editor shows none of a game's stderr, and a game that dies sends it nothing. So a game the
// editor runs, under its debugger, also writes the report to a file in the project's `.godot`
// folder, and the editor, which watches that file, shows it in its Output as an error. Any other
// game, an exported one among them, keeps the report in `user://` for a look after the fact.
package godot

import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:sys/linux"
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
	rename :: proc "c" (from: cstring, to: cstring) -> i32 ---
	alarm :: proc "c" (seconds: u32) -> u32 ---
	dlopen :: proc "c" (path: cstring, flags: i32) -> rawptr ---
	dlsym :: proc "c" (lib: rawptr, name: cstring) -> rawptr ---
	dlclose :: proc "c" (lib: rawptr) -> i32 ---
}
// RTLD_LAZY | RTLD_NOLOAD: another reference to a library that is loaded, or nil.
@(private = "file")
DLOPEN_LOADED :: 0x1 | 0x4

@(private = "file")
CRASH_SIGNALS :: [5]posix.Signal{.SIGSEGV, .SIGBUS, .SIGILL, .SIGFPE, .SIGABRT}
// The most frames of this library a report names.
@(private = "file")
CRASH_FRAMES :: 64
// The most frames a report looks through for them. A recursion of scripts or of the engine puts
// thousands of its own over the call that came from here.
@(private = "file")
CRASH_DEPTH :: 32 * 1024
// The frames of the thread that reports. Too many for its signal stack.
@(private = "file")
crash_frames: [CRASH_DEPTH]rawptr
// Seconds from the fault to the SIGALRM that ends a process its crash handlers hang. The engine's
// handler allocates, so it waits for good when the fault came inside `malloc`, with the heap's lock
// held. Its own pass must finish, though. It is mostly one addr2line run over the engine's executable:
// a second for a stock engine, and 23 to 46 seconds for GNU addr2line on a 2 GB engine built with
// debug symbols.
@(private = "file")
CRASH_ALARM :: 120

@(private = "file")
crash_previous: [len(CRASH_SIGNALS)]posix.sigaction_t
@(private = "file")
crash_installed: bool
// The library unloaded, but its code stays in the process (`crash_report_uninstall`).
crash_stayed: bool
// The id of the thread that reports, 0 for none. It goes back to 0 only when that thread's fault had
// no frame of this library.
@(private = "file")
crash_busy: i32
// This library's path, NUL-terminated, and its load address, found at install: the handler may not
// allocate or call the engine.
@(private = "file")
crash_lib: [4096]byte
@(private = "file")
crash_base: uintptr
// The bytes of an alternate stack, which lets a stack overflow report. SIGSTKSZ is too small: the
// kernel's signal frame, with the AVX-512 state, takes about 3 KiB of it, and the handler and dladdr
// overran the rest. The page below, CRASH_GUARD bytes, takes no access, so an overrun ends the
// process there and never writes into a neighbor.
@(private = "file")
CRASH_STACK :: 64 * 1024
@(private = "file")
CRASH_GUARD :: 4096

// The report file, its name while the game writes it, and its name once the editor has shown it,
// each NUL-terminated: `res://.godot/odin_crash.<library file>.log` for a game the editor runs under
// its debugger, `user://odin_crash.<library file>.log` for any other. A game writes the report there
// when `crash_writing`, and names the file on stderr when `crash_kept`, the `user://` one; the editor
// checks for it every 60th main loop frame when `crash_watching`.
@(private = "file")
CRASH_PATH_MAX :: 4096
@(private = "file")
crash_file, crash_file_part, crash_file_shown: [CRASH_PATH_MAX]byte
@(private = "file")
crash_writing, crash_kept: bool
// Read by the main loop callbacks (class.odin).
crash_watching: bool
@(private = "file")
crash_watch_frames: int
// The most of a report the editor shows.
@(private = "file")
crash_text: [64 * 1024]byte

// Installs the handler, at scene level, but not in the editor of a .NET build (`crash_editor_csharp`).
// Logs an engine error and installs nothing when it cannot find this library's path or a signal will
// not take the handler.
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
	if crash_editor_csharp() { return }
	crash_lines_load(cstring(&crash_lib[0]))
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
	// The first `backtrace` of a process loads libgcc, which allocates. In the handler that would wait
	// for good when the fault came inside `malloc`, so it happens here.
	warm: [4]rawptr
	backtrace(&warm[0], len(warm))
	crash_installed = true
	// The main thread keeps its stack for the life of the process. A second library, and this one
	// after a hot reload, finds it there and uses it.
	crash_stack_make()
}

// Whether this is the editor of a .NET build. Its runtime installs signal handlers after this library
// has, and keeps a pointer to the ones it replaced. The library could then never leave the process
// (`crash_report_uninstall`), and the first hot reload would fail. The engine registers the class
// CSharpScript in those builds alone, before any library reaches scene level.
@(private = "file")
crash_editor_csharp :: proc "contextless" () -> bool {
	if !engine_is_editor_hint(engine_singleton()) { return false }
	name := static_name("CSharpScript")
	return class_db_class_exists(class_db_singleton(), name)
}

// Gives this thread an alternate signal stack when the report is on and the thread has none, and
// returns its mapping, which `crash_stack_free` takes. Nil when there is nothing to free: another
// library's stack, or the engine's, serves as well. The install runs before the first class is
// registered, so no thread can join before it.
crash_stack_make :: proc "contextless" () -> rawptr {
	old: posix.stack_t
	if !crash_installed || posix.sigaltstack(nil, &old) != .OK || .DISABLE not_in old.ss_flags { return nil }
	at := posix.mmap(nil, CRASH_GUARD + CRASH_STACK, {.READ, .WRITE}, {.PRIVATE, .ANONYMOUS})
	if at != posix.MAP_FAILED {
		stack := posix.stack_t{ss_sp = rawptr(uintptr(at) + CRASH_GUARD), ss_size = CRASH_STACK}
		if posix.mprotect(at, CRASH_GUARD, {}) == .OK && posix.sigaltstack(&stack, nil) == .OK { return at }
		posix.munmap(at, CRASH_GUARD + CRASH_STACK)
	}
	raw_error("odin: no alternate signal stack for this thread: a stack overflow on it goes unreported", "crash_stack_make", #file, #line, 1)
	return nil
}

// Frees `at`, from `crash_stack_make` on this thread, nil included. Another library may have put its
// own stack over ours since: that one stays.
crash_stack_free :: proc "contextless" (at: rawptr) {
	if at == nil { return }
	old: posix.stack_t
	if posix.sigaltstack(nil, &old) == .OK && old.ss_sp == rawptr(uintptr(at) + CRASH_GUARD) {
		off := posix.stack_t{ss_flags = {.DISABLE}}
		posix.sigaltstack(&off, nil)
	}
	posix.munmap(at, CRASH_GUARD + CRASH_STACK)
}

// Sets up the report file, after `crash_report_install` and the variant procs: the editor watches
// for it, a game writes it, in `user://` unless the editor runs it under its debugger. The editor
// watches without a handler of its own too: the report is the game's.
crash_file_install :: proc() {
	lib := string(cstring(&crash_lib[0]))
	if lib == "" { return }
	if engine_is_editor_hint(engine_singleton()) {
		crash_watching = crash_file_find(lib, "res://.godot/")
	} else if !crash_installed {
		return
	} else if engine_debugger_is_active(engine_debugger_singleton()) {
		crash_writing = crash_file_find(lib, "res://.godot/")
	} else {
		crash_writing = crash_file_find(lib, "user://")
		crash_kept = crash_writing
	}
}

// Finds the report file's paths for the library at `lib`, in the folder `dir`. Logs an engine error
// and returns false when a path does not fit.
@(private = "file")
crash_file_find :: proc(lib: string, dir: string) -> bool {
	// The paths are copied out, so they take the heap and go back here: a temporary allocator guard
	// cannot roll back the arena's first block, and this may be its first use.
	name := fmt.aprintf("%sodin_crash.%s.log", dir, lib[strings.last_index_byte(lib, '/') + 1:])
	defer delete(name)
	res := string_of(name)
	defer destroy[.STRING](&res)
	abs := project_settings_globalize_path(project_settings_singleton(), res)
	defer destroy[.STRING](&abs)
	path := utf8(abs)
	defer delete(path)
	outs := [3]^[CRASH_PATH_MAX]byte{&crash_file, &crash_file_part, &crash_file_shown}
	suffixes := [3]string{"", ".part", ".shown"}
	for out, i in outs {
		suffix := suffixes[i]
		if len(path) + len(suffix) >= CRASH_PATH_MAX {
			error("the fatal-signal report file is off: its path is longer than %d bytes", CRASH_PATH_MAX - 1)
			return false
		}
		copy(out[:], path)
		copy(out[len(path):], suffix)
		out[len(path) + len(suffix)] = 0
	}
	return true
}

// Shows the report a game left in the report file, once, as an engine error, then renames the file
// so it shows no more. The editor calls it each main loop frame; it checks every 60th.
crash_watch :: proc() {
	crash_watch_frames += 1
	if crash_watch_frames % 60 != 0 { return }
	fd := posix.open(cstring(&crash_file[0]), {.CLOEXEC})
	if fd < 0 { return }
	n := 0
	for _ in 0 ..< len(crash_text) {
		got := posix.read(fd, &crash_text[n], uint(len(crash_text) - n))
		if got <= 0 { break }
		n += int(got)
		if n == len(crash_text) { break }
	}
	posix.close(fd)
	if rename(cstring(&crash_file[0]), cstring(&crash_file_shown[0])) != 0 {
		error("the fatal-signal report file is off: it does not rename to %s", cstring(&crash_file_shown[0]))
		crash_watching = false
	}
	error("a game this editor ran stopped on a fatal signal; its report, from %s:%s", cstring(&crash_file_shown[0]), string(crash_text[:n]))
}

// Where the action that names this library's handler for a signal is.
@(private = "file")
Crash_Place :: enum u8 {
	None,    // nowhere: the signal has its default action again
	Process, // the process's own
	Library, // another Odin library's, kept as the one it replaced
	Unknown, // kept by code this library cannot ask
}
// The most Odin libraries `crash_find` asks.
@(private = "file")
CRASH_LIBRARIES :: 64

// Puts back the handlers the install replaced, before the library unloads. The alternate stacks stay:
// they hold none of this library's code, and another library may rely on them.
// A library that installed later has its handler in front, and keeps a pointer to this one's for a
// fault that is not its own. An Odin library's copy of that pointer is replaced here, so the chain
// closes over this library. Other code's copy is out of reach, and may be called at any later fault.
// This library's code then stays in the process, with its handlers, which find no frame of their own
// and pass each fault on.
crash_report_uninstall :: proc "contextless" () {
	kept: [len(CRASH_SIGNALS)]^posix.sigaction_t
	places: [len(CRASH_SIGNALS)]Crash_Place
	stay := false
	if crash_installed {
		for sig, i in CRASH_SIGNALS {
			kept[i], places[i] = crash_find(sig)
			stay ||= places[i] == .Unknown
		}
	}
	if stay {
		// The reference is never given back. Nothing is logged here, since every exit comes this way
		// too: a load that is refused says why (`entry`).
		crash_stayed = true
		if dlopen(cstring(&crash_lib[0]), DLOPEN_LOADED) == nil {
			raw_error("odin: another library's signal handler may still call this one, which could not be kept loaded: a fatal signal may end without a report", "crash_report_uninstall", #file, #line, 1)
		}
	} else if crash_installed {
		for sig, i in CRASH_SIGNALS {
			#partial switch places[i] {
			case .Process: posix.sigaction(sig, &crash_previous[i], nil)
			case .Library: kept[i]^ = crash_previous[i]
			}
		}
		crash_installed = false
	}
	crash_lines_free()
	crash_writing, crash_kept, crash_watching = false, false, false
}

// Finds the action that names this library's handler for `sig`: the process's, or the one an Odin
// library in front of it keeps, whose address it returns.
@(private = "file")
crash_find :: proc "contextless" (sig: posix.Signal) -> (kept: ^posix.sigaction_t, place: Crash_Place) {
	now: posix.sigaction_t
	if posix.sigaction(sig, nil, &now) != .OK { return nil, .Unknown }
	at := rawptr(now.sa_sigaction)
	if at == rawptr(crash_handler) { return nil, .Process }
	for _ in 0 ..< CRASH_LIBRARIES {
		if at == rawptr(posix.SIG_DFL) || at == rawptr(posix.SIG_IGN) { return nil, .None }
		info: Dl_info
		if dladdr(at, &info) == 0 || info.fname == nil { break }
		lib := dlopen(info.fname, DLOPEN_LOADED)
		if lib == nil { break }
		ask := (proc "c" (posix.Signal, rawptr) -> ^posix.sigaction_t)(dlsym(lib, CRASH_PREVIOUS))
		dlclose(lib)
		// The library is still loaded: this only gave back the reference taken above.
		if ask == nil { break }
		kept = ask(sig, at)
		if kept == nil { break }
		at = rawptr(kept.sa_sigaction)
		if at == rawptr(crash_handler) { return kept, .Library }
	}
	return nil, .Unknown
}

@(private = "file")
CRASH_PREVIOUS :: "godot_odin_crash_previous"

// The action this library's handler for `sig` replaced, for another Odin library that unloads and
// has its handler there (`crash_find`). Nil when `handler` is not this library's.
@(export, link_name = CRASH_PREVIOUS)
crash_previous_of :: proc "c" (sig: posix.Signal, handler: rawptr) -> ^posix.sigaction_t {
	if handler != rawptr(crash_handler) { return nil }
	for s, i in CRASH_SIGNALS { if s == sig { return &crash_previous[i] } }
	return nil
}

@(private = "file")
crash_restore :: proc "contextless" () {
	if !crash_installed { return }
	for sig, i in CRASH_SIGNALS { posix.sigaction(sig, &crash_previous[i], nil) }
	crash_installed = false
}

@(private = "file")
crash_handler :: proc "c" (sig: posix.Signal, info: ^posix.siginfo_t, uctx: rawptr) {
	// One thread reports. The handlers stay in place meanwhile: one bug in a worker group faults on many
	// threads at once, and the default action would end the process under the report. The others wait
	// here for the process to end. Only a report that found no frame of this library lets the next
	// thread try, as the handler that then takes the fault, such as a managed runtime's, may recover.
	// This thread again is a fault of another signal inside the report: it goes to the replaced
	// handlers. One of the same signal is blocked, so the kernel ends the process, with the part of
	// the report written so far.
	me := i32(linux.gettid())
	for {
		who, first := intrinsics.atomic_compare_exchange_strong(&crash_busy, 0, me)
		if first {
			// Another Odin library's handler, in front of this one, may have set it for its own report.
			left := alarm(CRASH_ALARM)
			// The faulting instruction, from the signal's ucontext: x86_64 keeps RIP at gregs[16], and
			// gregs starts 40 bytes in, after uc_flags, uc_link and uc_stack.
			pc: uintptr
			when ODIN_ARCH == .amd64 {
				if uctx != nil { pc = (^uintptr)(uintptr(uctx) + 40 + 16 * 8)^ }
			}
			// A fault's address, which only a signal the kernel raised for one carries.
			at: uintptr
			if (sig == .SIGSEGV || sig == .SIGBUS) && info != nil && (^i32)(uintptr(info) + 8)^ > 0 {
				at = uintptr(info.si_addr)
			}
			if !crash_report(sig, pc, at) {
				alarm(left)
				crash_restore()
				intrinsics.atomic_store(&crash_busy, 0)
			} else {
				// An instruction in no loaded module may be a managed runtime's compiled code, with an
				// Odin proc further out on the stack. That runtime's handler can recover, and a game
				// that goes on must not meet the alarm. A jump through a bad pointer looks the same:
				// it has its report, and only loses the alarm.
				module: Dl_info
				if pc != 0 && dladdr(rawptr(pc), &module) == 0 { alarm(0) }
			}
			break
		}
		if who == me { break }
		nap := posix.timespec{tv_nsec = 1_000_000}
		posix.nanosleep(&nap, nil)
	}
	// The replaced handlers go back: the fault, when it happens again on return, reaches them.
	crash_restore()
	// A signal sent by kill or raise has no fault to repeat on return, so it is raised again. On
	// Linux, si_code is the third int of siginfo_t, and is 0 or less for such a signal.
	if (^i32)(uintptr(info) + 8)^ <= 0 { posix.raise(sig) }
}

// Writes the report of a fault at `pc` on the address `fault`, each 0 when it is not known. False,
// with nothing written, when no frame is this library's and no coroutine's stack is full.
@(private = "file")
crash_report :: proc "contextless" (sig: posix.Signal, pc, fault: uintptr) -> bool {
	n := backtrace(&crash_frames[0], CRASH_DEPTH)
	offsets: [CRASH_FRAMES]uintptr
	// Frames above the fault are this handler's and the signal trampoline's.
	first := 0
	for f, i in crash_frames[:max(n, 0)] {
		if pc != 0 && uintptr(f) == pc {
			first = i
			break
		}
	}
	count := 0
	for f in crash_frames[first:max(n, 0)] {
		if count == len(offsets) { break }
		// `dladdr` is slow over thousands of frames, and the engine's own lie below every library.
		if uintptr(f) < crash_base { continue }
		info: Dl_info
		if dladdr(f, &info) == 0 || uintptr(info.fbase) != crash_base { continue }
		// Every frame but the faulting instruction is a return address, and its line is the call's, the
		// byte before it.
		at := uintptr(f)
		if at != pc { at -= 1 }
		offsets[count] = at - crash_base
		count += 1
	}
	full := false
	when ODIN_ARCH == .amd64 { full = coroutine_overflowed(fault) }
	if count == 0 && !full { return false }
	// The report goes where the engine's goes, stderr, and into the report file when there is one.
	// The file has its final name only once whole, so the editor never shows half a report.
	file := posix.FD(-1)
	if crash_writing {
		file = posix.open(cstring(&crash_file_part[0]), {.RDWR, .CREAT, .TRUNC, .CLOEXEC}, {.IRUSR, .IWUSR, .IRGRP, .IROTH})
	}
	crash_write(file, "\nodin: fatal signal ")
	crash_write(file, crash_signal_name(sig))
	crash_write(file, ", this library's frames, innermost first, as offsets in ")
	crash_write(file, string(cstring(&crash_lib[0])))
	crash_write(file, ":\n")
	if full {
		crash_write(file, "odin: a coroutine's stack is full: too deep a recursion, or too large locals, in it or in what it called\n")
	}
	// A failed bounds or slice check in a "contextless" proc prints its index and range to stderr
	// through a raw write, which no context reaches, then traps in `runtime.bounds_trap`; one with a
	// context logs them through `assertion_failure`, which traps there. An optimized build inlines that trap,
	// which its DW_TAG_inlined_subroutine entries then name, in a `-debug` build only.
	trap: [16]Crash_Inline
	inlined := pc >= crash_base && crash_lines_inlined(u64(pc - crash_base), &trap) > 0
	if pc - uintptr(rawptr(runtime.bounds_trap)) < 16 || (inlined && trap[0].name == "runtime::bounds_trap") {
		crash_write(file, "odin: a failed bounds check, whose index and range went to stderr only, stopped it\n")
	}
	if !crash_lines_have() {
		crash_write(file, "odin: this library has no line table, so the frames have no file and line: build it with -debug\n")
	}
	// One line a frame, as `addr2line -a -f -i -p` prints it: `0x<offset>: <proc> at <file>:<line>`.
	// Code inlined into the proc names the innermost inlined proc there, then one
	// ` (inlined by) <proc> at <file>:<line>` line for each call it was inlined at, outward.
	// A run of one frame, as a deep recursion leaves, prints once with how many more times it repeats.
	repeats := 0
	for at, k in offsets[:count] {
		if k > 0 && at == offsets[k - 1] {
			repeats += 1
			if k + 1 < count { continue }
		}
		if repeats > 0 {
			crash_write(file, "odin: the frame above repeats ")
			crash_int(file, repeats)
			crash_write(file, " more times\n")
			repeats = 0
			if at == offsets[k - 1] { continue }
		}
		hex: [19]byte
		crash_hex(&hex, at)
		crash_write(file, string(hex[:18]))
		fn, dir, name, line := crash_lines_find(u64(at))
		inlined: [16]Crash_Inline
		n := crash_lines_inlined(u64(at), &inlined)
		crash_write(file, ": ")
		inner := inlined[0].name if n > 0 else fn
		crash_write(file, inner if inner != "" else "??")
		crash_write(file, " at ")
		crash_at(file, dir, name, line)
		for i in 0 ..< n {
			outer := inlined[i + 1].name if i + 1 < n else fn
			crash_write(file, " (inlined by) ")
			crash_write(file, outer if outer != "" else "??")
			crash_write(file, " at ")
			crash_at(file, inlined[i].dir, inlined[i].file, inlined[i].line)
		}
	}
	if n == CRASH_FRAMES {
		crash_write(file, "odin: the outer frames are past the first ")
		crash_int(file, CRASH_FRAMES)
		crash_write(file, " and are left out\n")
	}
	if file >= 0 {
		posix.close(file)
		if rename(cstring(&crash_file_part[0]), cstring(&crash_file[0])) != 0 {
			crash_write(-1, "odin: the report file did not take its name, so it stays at ")
			crash_write(-1, string(cstring(&crash_file_part[0])))
			crash_write(-1, "\n")
		} else if crash_kept {
			crash_write(-1, "odin: this report is also in ")
			crash_write(-1, string(cstring(&crash_file[0])))
			crash_write(-1, "\n")
		}
	} else if crash_writing {
		crash_write(-1, "odin: the report file does not open, so this report is on stderr only: ")
		crash_write(-1, string(cstring(&crash_file_part[0])))
		crash_write(-1, "\n")
	}
	return true
}

@(private = "file")
crash_signal_name :: proc "contextless" (sig: posix.Signal) -> string {
	#partial switch sig {
	case .SIGSEGV: return "SIGSEGV"
	case .SIGBUS: return "SIGBUS"
	case .SIGILL: return "SIGILL, which a failed assert, panic or bounds check raises"
	case .SIGFPE: return "SIGFPE"
	case .SIGABRT: return "SIGABRT, which glibc raises for a double free or a heap overrun it found"
	}
	return "?"
}

// Writes `<dir>/<name>:<line>` and a newline: `??` for no file, and `?` for line 0, which is
// code of no line.
@(private = "file")
crash_at :: proc "contextless" (file: posix.FD, dir, name: string, line: int) {
	if name == "" {
		crash_write(file, "??:?\n")
		return
	}
	if dir != "" && name[0] != '/' {
		crash_write(file, dir)
		crash_write(file, "/")
	}
	crash_write(file, name)
	if line == 0 {
		crash_write(file, ":?\n")
		return
	}
	crash_write(file, ":")
	crash_int(file, line)
	crash_write(file, "\n")
}

// Writes `v`, at least 0, in decimal.
@(private = "file")
crash_int :: proc "contextless" (file: posix.FD, v: int) {
	digits: [20]byte
	i := len(digits)
	for rest := max(v, 0); ; rest /= 10 {
		i -= 1
		digits[i] = '0' + byte(rest % 10)
		if rest < 10 { break }
	}
	crash_write(file, string(digits[i:]))
}

// Writes `v` as "0x" and 16 hex digits, NUL-terminated.
@(private = "file")
crash_hex :: proc "contextless" (out: ^[19]byte, v: uintptr) {
	digits := "0123456789abcdef"
	out[0], out[1] = '0', 'x'
	for i in 0 ..< 16 { out[17 - i] = digits[(v >> (uint(i) * 4)) & 0xf] }
	out[18] = 0
}

// Writes `s` to stderr, and to `file` when it is open.
@(private = "file")
crash_write :: proc "contextless" (file: posix.FD, s: string) {
	posix.write(2, raw_data(s), len(s))
	if file >= 0 { posix.write(file, raw_data(s), len(s)) }
}
