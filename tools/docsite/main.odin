// Writes the API docs site from the .odin-doc file that `odin doc -doc-format -all-packages` makes:
// a home page, one page per package of this repo (package godot split by source file), a search
// index and the site's CSS and JS. tools/docsite.sh runs it; see that script for the arguments.
//
//     docsite <all.odin-doc> <repo root> <out dir> <source url>
//
// Each declaration shows its source text, cut from the file at the position the doc file gives,
// and its doc comment. A class package entry such as `node.add_child`, an alias of
// `godot.node_add_child`, shows the declaration it names, and the generated declarations it
// names have no page of their own in package godot.
package docsite

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import doc "core:odin/doc-format"

STYLE  :: #load("style.css", string)
SCRIPT :: #load("search.js", string)

// One page of the site: the entries of package `pkg` declared in `file`, or in every file when
// `file` is 0.
Page :: struct {
	pkg:     doc.Pkg_Index,
	file:    doc.File_Index,
	url:     string, // from the site root, e.g. "godot/node/index.html"
	title:   string,
	entries: [dynamic]Entry,
}

// One declaration on a page. `target` is the declaration shown: the entity itself, or the one an
// alias names.
Entry :: struct {
	name:   string,
	entity: doc.Entity_Index,
	target: doc.Entity_Index,
}

Site :: struct {
	base:     ^doc.Header_Base,
	files:    []doc.File,
	pkgs:     []doc.Pkg,
	ents:     []doc.Entity,
	root:     string, // the repo root, with a trailing slash
	out:      string,
	source:   string, // the repo's file URL prefix, e.g. https://github.com/o/r/blob/main
	texts:    map[doc.File_Index]string,
	ours:     [dynamic]doc.Pkg_Index, // packages under root, sorted by path
	pages:    [dynamic]Page,
	// Where each declaration is documented, keyed "rel.name" (rel as in pkg_rel), as a URL from the
	// site root with its anchor. Signatures link the type names they find here.
	urls:     map[string]string,
	// The godot entity each class package alias names, keyed by the alias entity.
	aliases:  map[doc.Entity_Index]doc.Entity_Index,
	aliased:  map[doc.Entity_Index]bool,
}

main :: proc() {
	if len(os.args) != 5 {
		fmt.eprintln("usage: docsite <all.odin-doc> <repo root> <out dir> <source url>")
		os.exit(2)
	}
	s: Site
	load(&s, os.args[1])
	s.root = strings.concatenate({strings.trim_right(os.args[2], "/"), "/"})
	s.out = os.args[3]
	s.source = strings.trim_right(os.args[4], "/")
	find_packages(&s)
	find_aliases(&s)
	plan_pages(&s)
	for &p in s.pages {
		write_page(&s, &p)
	}
	write_home(&s)
	write_search(&s)
	write_file(&s, "style.css", STYLE)
	write_file(&s, "search.js", SCRIPT)
	fmt.printfln("docsite: wrote %d pages to %s", len(s.pages) + 1, s.out)
}

fail :: proc(format: string, args: ..any) -> ! {
	fmt.eprintfln(format, ..args)
	os.exit(1)
}

load :: proc(s: ^Site, path: string) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fail("docsite: cannot read %s: %v", path, err)
	}
	h, rerr := doc.read_from_bytes(data)
	if rerr != nil {
		fail("docsite: %s is not an .odin-doc file this Odin reads: %v", path, rerr)
	}
	s.base = &h.base
	s.files = doc.from_array(s.base, h.files)
	s.pkgs = doc.from_array(s.base, h.pkgs)
	s.ents = doc.from_array(s.base, h.entities)
}

str :: proc(s: ^Site, x: doc.String) -> string {
	return doc.from_string(s.base, x)
}

// The package's path from the repo root, e.g. "godot/node", or "" for one outside the repo.
pkg_rel :: proc(s: ^Site, p: doc.Pkg_Index) -> string {
	full := str(s, s.pkgs[p].fullpath)
	if !strings.has_prefix(full, s.root) {
		return ""
	}
	return full[len(s.root):]
}

// The packages to document: those under the repo root, except the umbrella package that imports
// them all (it lies outside the root) and anything under tmp/.
find_packages :: proc(s: ^Site) {
	for i in 1 ..< len(s.pkgs) {
		rel := pkg_rel(s, doc.Pkg_Index(i))
		if rel == "" || strings.has_prefix(rel, "tmp/") || strings.has_prefix(rel, "tools/") {
			continue
		}
		append(&s.ours, doc.Pkg_Index(i))
	}
	if len(s.ours) == 0 {
		fail("docsite: no package lies under %s", s.root)
	}
	sort_site = s
	slice.sort_by(s.ours[:], proc(a, b: doc.Pkg_Index) -> bool {
		// Package godot first, then gdextension, then the class packages by name.
		return sort_key(a) < sort_key(b)
	})
}

// The site the sort procs read, as slice.sort_by takes no closure: set before the first sort.
sort_site: ^Site

sort_key :: proc(p: doc.Pkg_Index) -> string {
	rel := pkg_rel(sort_site, p)
	switch rel {
	case "godot":       return "0"
	case "gdextension": return "1"
	}
	return strings.concatenate({"2", rel}, context.temp_allocator)
}

// Public entries of a package: no private ones, no imports or foreign libraries.
public_entries :: proc(s: ^Site, p: doc.Pkg_Index) -> []doc.Scope_Entry {
	all := doc.from_array(s.base, s.pkgs[p].entries)
	kept := make([dynamic]doc.Scope_Entry, 0, len(all))
	for se in all {
		e := &s.ents[se.entity]
		if .Private in e.flags || strings.has_prefix(str(s, se.name), "_") {
			continue
		}
		#partial switch e.kind {
		case .Constant, .Variable, .Type_Name, .Procedure, .Proc_Group:
			append(&kept, se)
		}
	}
	return kept[:]
}

// Finds what the class packages alias (`add_child :: godot.node_add_child`): marks each godot
// entity a class package names, and maps each type alias entity to the godot entity it names.
find_aliases :: proc(s: ^Site) {
	godot_names: map[string]doc.Entity_Index
	for p in s.ours {
		if pkg_rel(s, p) != "godot" {
			continue
		}
		for se in public_entries(s, p) {
			godot_names[str(s, se.name)] = se.entity
		}
	}
	for p in s.ours {
		rel := pkg_rel(s, p)
		if !strings.has_prefix(rel, "godot/") {
			continue
		}
		for se in public_entries(s, p) {
			// A proc alias's scope entry is godot's entity itself, declared in a godot file.
			if s.files[s.ents[se.entity].pos.file].pkg != p {
				s.aliased[se.entity] = true
				continue
			}
			// A type alias is an entity of its own, `Node :: godot.Node`.
			line := source_line(s, se.entity)
			_, _, rhs := strings.partition(line, "::")
			rhs = strings.trim_space(rhs)
			if !strings.has_prefix(rhs, "godot.") {
				continue
			}
			target, ok := godot_names[rhs[len("godot."):]]
			if !ok {
				fail("docsite: %s.%s names %s, which package godot does not declare", rel, str(s, se.name), rhs)
			}
			s.aliases[se.entity] = target
			s.aliased[target] = true
		}
	}
}
