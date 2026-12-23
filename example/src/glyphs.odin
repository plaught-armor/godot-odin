// A TextServer written in Odin: its glyph virtual returns a plain address, which crosses as it is.
package example

import "../../godot"

// The engine's Glyph, as its text server reads one from `_shaped_text_get_glyphs`.
Glyph :: struct {
	start, end:          i32,
	count, repeat:       u8,
	flags:               u16,
	x_off, y_off:        f32,
	advance:             f32,
	font_rid:            godot.RID,
	font_size, index:    i32,
	span_index:          i32,
}

Glyphs :: struct {
	glyphs: [2]Glyph,
}

register_glyphs :: proc() {
	c := godot.class(Glyphs, "Glyphs", "TextServerExtension")
	godot.override_text_server_extension_shaped_text_get_glyph_count(c, proc(self: ^Glyphs, shaped: godot.RID) -> i64 {
		return len(self.glyphs)
	})
	godot.override_text_server_extension_shaped_text_get_glyphs(c, proc(self: ^Glyphs, shaped: godot.RID) -> rawptr {
		self.glyphs = {
			{start = 1, end = 2, count = 3, advance = 4.5, font_size = 16, index = 77},
			{start = 5, end = 6, index = 88},
		}
		return &self.glyphs
	})
}
