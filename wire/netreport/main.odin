package netreport

// Prints what took the bandwidth in a recording that wire/inspect made:
//
//	odin run wire/netreport -- FILE [-from SECOND] [-to SECOND] [-conn N] [-top N] [-seconds]

import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strconv"
import "core:strings"
import "../inspect"

USAGE :: `Prints what took the bandwidth in a recording of a wire endpoint.

netreport FILE [-from SECOND] [-to SECOND] [-conn N] [-top N] [-seconds]

  -from, -to  only this part of the recording
  -conn       only this connection's messages (the number before the dot in CONNECTIONS)
  -top        how many of the largest messages and busiest connections to list, 10 if not given
  -seconds    a line for every second too
`

Args :: struct {
	path:   string,
	filter: inspect.Filter,
	print:  inspect.Print,
}

@(require_results)
args_parse :: proc(args: []string) -> (a: Args, ok: bool) {
	a.filter.conn = -1
	a.print.top = 10
	for i := 0; i < len(args); i += 1 {
		if args[i] == "-seconds" { a.print.seconds = true; continue }
		if !strings.has_prefix(args[i], "-") {
			if a.path != "" { return }
			a.path = args[i]
			continue
		}
		if i + 1 == len(args) { return }
		v := args[i + 1]
		switch args[i] {
		case "-from": a.filter.from = strconv.parse_f64(v) or_return
		case "-to": a.filter.to = strconv.parse_f64(v) or_return
		case "-conn": a.filter.conn = strconv.parse_int(v) or_return
		case "-top": a.print.top = strconv.parse_int(v) or_return
		case: return
		}
		i += 1
	}
	f := a.filter
	return a, a.path != "" && f.from >= 0 && f.from < 1e9 && f.to >= 0 && f.to < 1e9 && f.conn >= -1 && a.print.top >= 0
}

run :: proc() -> int {
	a, ok := args_parse(os.args[1:])
	if !ok { fmt.eprint(USAGE); return 2 }
	arena: virtual.Arena
	if err := virtual.arena_init_growing(&arena); err != nil { fmt.eprintln("netreport: no memory"); return 1 }
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	file, err := os.read_entire_file(a.path, context.allocator)
	if err != nil { fmt.eprintfln("netreport: %s: %v", a.path, err); return 1 }
	rep, fault := inspect.report_make(file, a.filter, context.allocator)
	switch fault {
	case .None, .Bad_Record:
	case .Not_A_Recording: fmt.eprintfln("netreport: %s is not a recording", a.path); return 1
	case .Bad_Header: fmt.eprintfln("netreport: %s has a damaged start", a.path); return 1
	case .No_Memory: fmt.eprintln("netreport: no memory"); return 1
	}
	b := strings.builder_make()
	inspect.report_print(&b, rep, a.print)
	fmt.print(strings.to_string(b))
	return 0
}

main :: proc() {
	os.exit(run())
}
