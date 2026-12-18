package docsite

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import doc "core:odin/doc-format"

write_file :: proc(s: ^Site, url, text: string) {
	path, jerr := filepath.join({s.out, url}, context.allocator)
	if jerr != nil {
		fail("docsite: cannot join %s and %s: %v", s.out, url, jerr)
	}
	if err := os.make_directory_all(filepath.dir(path)); err != nil && err != .Exist {
		fail("docsite: cannot make the folder of %s: %v", path, err)
	}
	if err := os.write_entire_file(path, text); err != nil {
		fail("docsite: cannot write %s: %v", path, err)
	}
}

// "../" once per folder of `url`, to reach the site root from its page: the site works under any
// path, such as a project page's /godot-odin/.
up_from :: proc(url: string) -> string {
	return strings.repeat("../", strings.count(url, "/"))
}

escape :: proc(b: ^strings.Builder, text: string) {
	for c in transmute([]byte)text {
		switch c {
		case '<': strings.write_string(b, "&lt;")
		case '>': strings.write_string(b, "&gt;")
		case '&': strings.write_string(b, "&amp;")
		case '"': strings.write_string(b, "&quot;")
		case:     strings.write_byte(b, c)
		}
	}
}

write_head :: proc(b: ^strings.Builder, title, up: string) {
	fmt.sbprintf(b, `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>`)
	escape(b, title)
	fmt.sbprintf(b, ` - godot-odin API</title>
<link rel="stylesheet" href="%sstyle.css">
<script src="%ssearch.js" defer></script>
</head>
<body data-root="%s">
<header>
<a class="home" href="%sindex.html">godot-odin <span>API</span></a>
<div class="search"><input id="search" type="search" placeholder="Search (press /)" autocomplete="off" spellcheck="false"><ol id="results"></ol></div>
<a class="repo" href="https://github.com/plaught-armor/godot-odin">GitHub</a>
</header>
<main>
`, up, up, up, up)
}

write_foot :: proc(b: ^strings.Builder) {
	strings.write_string(b, "</main>\n</body>\n</html>\n")
}

write_page :: proc(s: ^Site, p: ^Page) {
	up := up_from(p.url)
	rel := pkg_rel(s, p.pkg)
	b := strings.builder_make()
	write_head(&b, p.title, up)
	if p.file != 0 {
		file := file_rel(s, p.file)
		fmt.sbprintf(&b, `<h1>package godot <span class="file">%s</span></h1>
<p class="meta"><a href="%s/%s">Source</a> · <a href="%sindex.html#godot">Other files of package godot</a></p>
`, file, s.source, file, up)
		write_prose(s, &b, file_doc(s, p.file), rel, up)
	} else {
		fmt.sbprintf(&b, "<h1>package %s</h1>\n", filepath.base(rel))
		fmt.sbprintf(&b, `<p class="meta"><code>import "%s"</code> · <a href="%s/%s">Source</a></p>
`, rel, s.source, rel)
		write_prose(s, &b, str(s, s.pkgs[p.pkg].docs), rel, up)
	}
	write_toc(s, &b, p)
	for en in p.entries {
		write_entry(s, &b, rel, up, en)
	}
	write_foot(&b)
	write_file(s, p.url, strings.to_string(b))
	strings.builder_destroy(&b)
}

// The names of the page by kind, as one compact list each.
write_toc :: proc(s: ^Site, b: ^strings.Builder, p: ^Page) {
	strings.write_string(b, `<nav class="toc">`)
	kind := doc.Entity_Kind.Invalid
	for en in p.entries {
		k := s.ents[en.target].kind
		if kind_heading(k) != kind_heading(kind) || kind == .Invalid {
			if kind != .Invalid {
				strings.write_string(b, "</ul>")
			}
			fmt.sbprintf(b, "<h2>%s</h2><ul>", kind_heading(k))
			kind = k
		}
		fmt.sbprintf(b, `<li><a href="#%s">%s</a></li>`, en.name, en.name)
	}
	if kind != .Invalid {
		strings.write_string(b, "</ul>")
	}
	strings.write_string(b, "</nav>\n")
}

write_entry :: proc(s: ^Site, b: ^strings.Builder, rel, up: string, en: Entry) {
	t := &s.ents[en.target]
	line := t.pos.line
	file := file_rel(s, t.pos.file)
	fmt.sbprintf(b, `<section class="decl" id="%s"><h3><a href="#%s">%s</a>`, en.name, en.name, en.name)
	if en.target != en.entity {
		fmt.sbprintf(b, ` <span class="alias">godot.%s</span>`, str(s, t.name))
	}
	fmt.sbprintf(b, ` <a class="src" href="%s/%s#L%d">source</a></h3>`, s.source, file, line)
	strings.write_string(b, "\n<pre><code>")
	// Names in the shown declaration resolve where it is declared: a class package alias shows
	// package godot's text.
	target_rel := pkg_rel(s, s.files[t.pos.file].pkg)
	write_code(s, b, strip_why(decl_text(s, en.target)), target_rel, up)
	strings.write_string(b, "</code></pre>\n")
	write_prose(s, b, str(s, t.docs), target_rel, up)
	strings.write_string(b, "</section>\n")
}

// Source text, with comments and strings marked and each name that a page documents linked.
// A name right before a `:` is a parameter or field, not a reference, and stays plain.
write_code :: proc(s: ^Site, b: ^strings.Builder, text, rel, up: string) {
	i := 0
	for i < len(text) {
		c := text[i]
		switch {
		case c == '/' && i + 1 < len(text) && (text[i + 1] == '/' || text[i + 1] == '*'):
			end := skip_comment(text, i)
			strings.write_string(b, `<span class="c">`)
			escape(b, text[i:end])
			strings.write_string(b, "</span>")
			i = end
		case c == '"' || c == '`' || c == '\'':
			end := min(skip_quoted(text, i), len(text))
			strings.write_string(b, `<span class="s">`)
			escape(b, text[i:end])
			strings.write_string(b, "</span>")
			i = end
		case is_ident_start(c):
			end := ident_end(text, i)
			write_name(s, b, text, i, end, rel, up)
			i = end
		case:
			escape(b, text[i:i + 1])
			i += 1
		}
	}
}

is_ident_start :: proc(c: byte) -> bool {
	return c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

// The end of the name at i, taking in one `pkg.` qualifier.
ident_end :: proc(text: string, i: int) -> int {
	j := i
	dots := 0
	for j < len(text) {
		c := text[j]
		if is_ident_start(c) || (c >= '0' && c <= '9') {
			j += 1
		} else if c == '.' && dots == 0 && j + 1 < len(text) && is_ident_start(text[j + 1]) {
			dots += 1
			j += 1
		} else {
			break
		}
	}
	return j
}

write_name :: proc(s: ^Site, b: ^strings.Builder, text: string, start, end: int, rel, up: string) {
	name := text[start:end]
	after := strings.trim_left(text[end:], " \t")
	is_label := strings.has_prefix(after, ":") && !strings.has_prefix(after, "::")
	url := "" if is_label else lookup(s, rel, name)
	if url == "" {
		escape(b, name)
		return
	}
	fmt.sbprintf(b, `<a href="%s%s">`, up, url)
	escape(b, name)
	strings.write_string(b, "</a>")
}

// A doc comment as HTML: paragraphs split at blank lines, indented runs as code, `- ` lines as
// a list, and `x` as code, linked when a page documents x.
write_prose :: proc(s: ^Site, b: ^strings.Builder, docs, rel, up: string) {
	text := strip_why(docs)
	rest := text
	para := make([dynamic]string, context.temp_allocator)
	for line in strings.split_lines_iterator(&rest) {
		if strings.trim_space(line) == "" {
			flush_block(s, b, para[:], rel, up)
			clear(&para)
			continue
		}
		append(&para, line)
	}
	flush_block(s, b, para[:], rel, up)
}

flush_block :: proc(s: ^Site, b: ^strings.Builder, lines: []string, rel, up: string) {
	if len(lines) == 0 {
		return
	}
	if strings.has_prefix(lines[0], "\t") || strings.has_prefix(lines[0], "    ") {
		strings.write_string(b, "<pre><code>")
		for line, n in lines {
			if n > 0 {
				strings.write_byte(b, '\n')
			}
			write_code(s, b, strings.trim_prefix(strings.trim_prefix(line, "\t"), "    "), rel, up)
		}
		strings.write_string(b, "</code></pre>\n")
		return
	}
	if strings.has_prefix(lines[0], "- ") {
		strings.write_string(b, "<ul>")
		for line in lines {
			if strings.has_prefix(line, "- ") {
				strings.write_string(b, "<li>")
			} else {
				strings.write_byte(b, ' ')
			}
			write_inline(s, b, strings.trim_prefix(line, "- "), rel, up)
		}
		strings.write_string(b, "</ul>\n")
		return
	}
	strings.write_string(b, "<p>")
	for line, n in lines {
		if n > 0 {
			strings.write_byte(b, ' ')
		}
		write_inline(s, b, strings.trim_space(line), rel, up)
	}
	strings.write_string(b, "</p>\n")
}

write_inline :: proc(s: ^Site, b: ^strings.Builder, line, rel, up: string) {
	rest := line
	for len(rest) > 0 {
		open := strings.index_byte(rest, '`')
		if open < 0 {
			break
		}
		close := strings.index_byte(rest[open + 1:], '`')
		if close < 0 {
			break
		}
		escape(b, rest[:open])
		code := rest[open + 1:][:close]
		url := lookup(s, rel, strings.trim_right(code, "()"))
		if url != "" {
			fmt.sbprintf(b, `<a href="%s%s">`, up, url)
		}
		strings.write_string(b, "<code>")
		escape(b, code)
		strings.write_string(b, "</code>")
		if url != "" {
			strings.write_string(b, "</a>")
		}
		rest = rest[open + 1 + close + 1:]
	}
	escape(b, rest)
}

write_home :: proc(s: ^Site) {
	b := strings.builder_make()
	write_head(&b, "Home", "")
	strings.write_string(&b, `<h1>godot-odin API</h1>
<p class="lead">Odin bindings for Godot's GDExtension API. Every declaration of every package, from the source.
The guides live in the repo: <a href="https://github.com/plaught-armor/godot-odin/blob/main/docs/getting-started.md">getting started</a>,
<a href="https://github.com/plaught-armor/godot-odin/blob/main/docs/api.md">API guide</a>.</p>
`)
	godot, gde := s.ours[0], s.ours[1]
	strings.write_string(&b, `<h2 id="godot">package godot</h2>
<p>The bindings and everything built on them, a page per source file.</p>
<table class="files">`)
	for p in s.pages {
		if p.pkg == godot {
			fmt.sbprintf(&b, `<tr><td><a href="%s">%s</a></td><td>`, p.url, file_stem(s, p.file))
			write_inline(s, &b, first_sentence(file_doc(s, p.file)), "godot", "")
			strings.write_string(&b, "</td></tr>\n")
		}
	}
	strings.write_string(&b, "</table>\n")
	fmt.sbprintf(&b, `<h2 id="gdextension"><a href="gdextension/index.html">package gdextension</a></h2>`)
	write_prose(s, &b, str(s, s.pkgs[gde].docs), "gdextension", "")
	strings.write_string(&b, `<h2 id="classes">Class packages</h2>
<p>Short names for each engine class's procs: <code>node.add_child</code> is <code>godot.node_add_child</code>.</p>
<ul class="grid">`)
	for p in s.pages {
		rel := pkg_rel(s, p.pkg)
		if strings.has_prefix(rel, "godot/") {
			fmt.sbprintf(&b, `<li><a href="%s">%s</a></li>`, p.url, filepath.base(rel))
		}
	}
	strings.write_string(&b, "</ul>\n")
	write_foot(&b)
	write_file(s, "index.html", strings.to_string(b))
}

// search.txt: one "name<TAB>url" line per documented name, as a reader writes it: `godot.x`,
// `gde.x` (the conventional import name of gdextension) or `node.x`.
write_search :: proc(s: ^Site) {
	keys, _ := slice.map_keys(s.urls)
	slice.sort(keys)
	b := strings.builder_make()
	for key in keys {
		rel, _, name := strings.partition(key, ".")
		pkg := filepath.base(rel)
		if rel == "gdextension" {
			pkg = "gde"
		}
		fmt.sbprintf(&b, "%s.%s\t%s\n", pkg, name, s.urls[key])
	}
	write_file(s, "search.txt", strings.to_string(b))
}
