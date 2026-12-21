#+build linux
package codec

// The Linux-only parts of the filter tests: page faults (getrusage), residency (mincore) and the
// huge page advice (/proc/self/smaps).

import "base:runtime"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sys/linux"
import "core:testing"
import "../transport"

// A tenth of a 4096-id server moving each tick makes every record dense. Init maps the whole
// history arena, so neither the first lap of SNAP_RING captures nor the next one takes more
// than a few minor faults (about 12 a lap). Were the arena left to fault in, the first lap
// would take one fault per 4 KiB page of it: about 1200.
@(test)
filter_ring_prefault :: proc(t: ^testing.T) {
	// The test runner's allocator zeroes each block itself, which faults the pages in; the heap
	// allocator hands back fresh zero pages untouched, as a game's server gets them.
	context.allocator = runtime.heap_allocator()
	w: Filter_World
	if !world_make(t, &w, 4096, 8, false) { return }
	defer world_free(&w)
	for i in 0 ..< 4096 {
		id, ok := server_spawn(&w.s, 0)
		if !testing.expect(t, ok) { return }
		ship_set(&w, id, f32(i) * 3.3337 + 0.00123)
	}
	testing.expect(t, server_capture(&w.s))
	lap: [3]linux.RUsage
	for tick in 0 ..< 2 * SNAP_RING {
		if tick % SNAP_RING == 0 { testing.expect_value(t, linux.getrusage(.THREAD, &lap[tick / SNAP_RING]), linux.Errno.NONE) }
		for j in 0 ..< 410 {
			id := u32((tick * 410 + j * 10) % 4096)
			ship_set(&w, id, f32(tick) + f32(id) * 1.7)
		}
		testing.expect(t, server_capture(&w.s))
	}
	testing.expect_value(t, linux.getrusage(.THREAD, &lap[2]), linux.Errno.NONE)
	for l in 0 ..< 2 {
		faults := lap[l + 1].minflt_word - lap[l].minflt_word
		testing.expectf(t, faults <= 32, "lap %d of %d captures took %d minor faults", l, SNAP_RING, faults)
	}
	testing.expect(t, resident_bytes(w.s.hist[0].arena) >= len(w.s.hist[0].arena))
}

// Init maps both history arenas whole. The server's takes 4 KiB pages (its mapping carries
// VM_NOHUGEPAGE, "nh" in smaps); the client's keeps huge pages.
@(test)
filter_history_prefault :: proc(t: ^testing.T) {
	context.allocator = runtime.heap_allocator()
	w: Filter_World
	if !world_make(t, &w, 4096, 8, false) { return }
	defer world_free(&w)
	a := w.s.hist[0].arena
	got := resident_bytes(a)
	testing.expectf(t, got >= len(a) && got <= len(a) + 2 * 4096, "%d of %d server arena bytes resident after init", got, len(a))
	nh, found := vma_nohuge(uintptr(raw_data(a)) + uintptr(len(a) / 2))
	testing.expect(t, found && nh, "the server arena's mapping lacks MADV_NOHUGEPAGE")

	ships := make(#soa[]Test_Ship, 4096)
	defer delete(ships)
	units := make(#soa[]Test_Unit, 8)
	defer delete(units)
	c: Client
	if !testing.expect(t, client_init(&c, &w.codec, {4096, 8}, {&ships, &units}, context.allocator)) { return }
	defer client_destroy(&c)
	a = c.hist[0].arena
	got = resident_bytes(a)
	testing.expectf(t, got >= len(a), "%d of %d client arena bytes resident after init", got, len(a))
	nh, found = vma_nohuge(uintptr(raw_data(a)) + uintptr(len(a) / 2))
	testing.expect(t, found && !nh, "the client arena's mapping carries MADV_NOHUGEPAGE")
}

// arena_no_huge_pages makes no call on an arena that holds no whole page: one under a page and
// unaligned (its rounded-up start lies past its rounded-down end), and one that straddles a page
// boundary without holding a whole page. An arena with a whole page in it is advised, with no
// error logged, and its mapping carries "nh".
@(test)
filter_no_huge_tiny :: proc(t: ^testing.T) {
	@(static) logged: int
	log :: proc(level: transport.Log_Level, msg: string) { if level == .Error { logged += 1 } }
	logged = 0
	buf, err := mem.alloc_bytes(4 * 4096, 4096, runtime.heap_allocator())
	if !testing.expect(t, err == nil) { return }
	defer mem.free_bytes(buf, runtime.heap_allocator())
	testing.expect(t, !arena_no_huge_pages(buf[1:101], log), "advised an arena under one page")
	testing.expect(t, !arena_no_huge_pages(buf[4000:4200], log), "advised an arena across a page edge")
	testing.expect(t, !arena_no_huge_pages(buf[0:0], log), "advised an empty arena")
	testing.expect(t, arena_no_huge_pages(buf[1:3 * 4096 + 1], log), "no advice on an arena holding whole pages")
	nh, found := vma_nohuge(uintptr(raw_data(buf)) + 4096)
	testing.expect(t, found && nh, "the advised pages lack MADV_NOHUGEPAGE")
	testing.expectf(t, logged == 0, "%d errors logged", logged)
}

// Whether the mapping holding p carries VM_NOHUGEPAGE, by /proc/self/smaps; found is false when
// no mapping holds p or smaps cannot be read.
vma_nohuge :: proc(p: uintptr) -> (nh, found: bool) {
	b, err := os.read_entire_file("/proc/self/smaps", context.allocator)
	if err != nil { return }
	defer delete(b)
	inside := false
	rest := string(b)
	for line in strings.split_lines_iterator(&rest) {
		if dash := strings.index_byte(line, '-'); dash > 0 && !strings.contains(line[:dash], ":") {
			sp := strings.index_byte(line, ' ')
			if sp < dash { continue }
			lo, ok1 := strconv.parse_u64_of_base(line[:dash], 16)
			hi, ok2 := strconv.parse_u64_of_base(line[dash + 1:sp], 16)
			inside = ok1 && ok2 && u64(p) >= lo && u64(p) < hi
		} else if inside && strings.has_prefix(line, "VmFlags:") {
			flags := line
			for f in strings.fields_iterator(&flags) { if f == "nh" { nh = true } }
			return nh, true
		}
	}
	return
}

// The bytes of b's pages that are resident, by mincore; a page b only partly covers counts whole.
resident_bytes :: proc(b: []u8) -> int {
	lo := uintptr(raw_data(b)) &~ 4095
	hi := (uintptr(raw_data(b)) + uintptr(len(b)) + 4095) &~ 4095
	vec := make([]b8, int(hi - lo) / 4096)
	defer delete(vec)
	if linux.mincore(rawptr(lo), uint(hi - lo), vec) != .NONE { return -1 }
	n := 0
	for v in vec { if v { n += 4096 } }
	return n
}
