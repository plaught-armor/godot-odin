package docsite

import "core:fmt"
import "core:slice"
import "core:strings"
import doc "core:odin/doc-format"

// Lays the site out: package godot gets a page per source file, where a generated file leaves out
// what a class package aliases (that package's page documents it); every other package gets one
// page. Then records where each declaration is documented, for links and search.
plan_pages :: proc(s: ^Site) {
	for p in s.ours {
		rel := pkg_rel(s, p)
		if rel == "godot" {
			plan_godot(s, p)
			continue
		}
		page := Page{pkg = p, url = fmt.aprintf("%s/index.html", rel), title = rel}
		for se in public_entries(s, p) {
			target := s.aliases[se.entity] or_else se.entity
			append(&page.entries, Entry{str(s, se.name), se.entity, target})
		}
		append(&s.pages, page)
	}
	for &page in s.pages {
		sort_entries(s, page.entries[:])
		rel := pkg_rel(s, page.pkg)
		for en in page.entries {
			url := fmt.aprintf("%s#%s", page.url, en.name)
			s.urls[fmt.aprintf("%s.%s", rel, en.name)] = url
			if en.target != en.entity {
				// The first class package to alias a godot declaration documents it.
				key := fmt.aprintf("godot.%s", str(s, s.ents[en.target].name))
				if key not_in s.urls {
					s.urls[key] = url
				}
			}
		}
	}
}

plan_godot :: proc(s: ^Site, p: doc.Pkg_Index) {
	by_file: map[doc.File_Index][dynamic]Entry
	for se in public_entries(s, p) {
		f := s.ents[se.entity].pos.file
		if se.entity in s.aliased && strings.has_prefix(file_stem(s, f), "gen_") {
			continue
		}
		if f not_in by_file {
			by_file[f] = make([dynamic]Entry)
		}
		append(&by_file[f], Entry{str(s, se.name), se.entity, se.entity})
	}
	files, _ := slice.map_keys(by_file)
	slice.sort_by(files, proc(a, b: doc.File_Index) -> bool {
		return file_stem(sort_site, a) < file_stem(sort_site, b)
	})
	for f in files {
		stem := file_stem(s, f)
		append(&s.pages, Page{
			pkg = p, file = f, entries = by_file[f],
			url = fmt.aprintf("godot/%s.html", stem),
			title = fmt.aprintf("godot: %s.odin", stem),
		})
	}
}

// Kind order on a page: types, then procedure groups, procedures, constants and variables; by
// name within a kind.
kind_rank :: proc(k: doc.Entity_Kind) -> int {
	#partial switch k {
	case .Type_Name:  return 0
	case .Proc_Group: return 1
	case .Procedure:  return 2
	case .Constant:   return 3
	}
	return 4
}

sort_entries :: proc(s: ^Site, entries: []Entry) {
	slice.sort_by(entries, proc(a, b: Entry) -> bool {
		ka := kind_rank(sort_site.ents[a.target].kind)
		kb := kind_rank(sort_site.ents[b.target].kind)
		if ka != kb {
			return ka < kb
		}
		return a.name < b.name
	})
}

kind_heading :: proc(k: doc.Entity_Kind) -> string {
	#partial switch k {
	case .Type_Name:  return "Types"
	case .Proc_Group: return "Procedure groups"
	case .Procedure:  return "Procedures"
	case .Constant:   return "Constants"
	}
	return "Variables"
}

// The URL of the page, from the site root, that documents `name` as seen from package `rel`:
// a qualified `gde.X` or `godot.X`, or a name of the package itself or of package godot (which
// the class packages alias their types from). "" when no page documents it.
lookup :: proc(s: ^Site, rel, name: string) -> string {
	qual, dot, last := strings.partition(name, ".")
	if dot != "" {
		switch qual {
		case "gde":   return s.urls[fmt.tprintf("gdextension.%s", last)] or_else ""
		case "godot": return s.urls[fmt.tprintf("godot.%s", last)] or_else ""
		}
		return ""
	}
	if url, ok := s.urls[fmt.tprintf("%s.%s", rel, name)]; ok {
		return url
	}
	return s.urls[fmt.tprintf("godot.%s", name)] or_else ""
}
