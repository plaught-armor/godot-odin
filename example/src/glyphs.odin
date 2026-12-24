// A TextServer written in Odin: its glyph virtual returns the address of an array, and its caret
// virtual fills a structure of the engine's.
package example

import "../../godot"

Glyphs :: struct {
	glyphs: [2]godot.Glyph,
}

register_glyphs :: proc() {
	c := godot.class(Glyphs, "Glyphs", "TextServerExtension")
	godot.override_text_server_extension_shaped_text_get_glyph_count(c, proc(self: ^Glyphs, shaped: godot.RID) -> i64 {
		return len(self.glyphs)
	})
	godot.override_text_server_extension_shaped_text_get_glyphs(c, proc(self: ^Glyphs, shaped: godot.RID) -> [^]godot.Glyph {
		self.glyphs = {
			{start = 1, end = 2, count = 3, advance = 4.5, font_size = 16, index = 77},
			{start = 5, end = 6, index = 88},
		}
		return raw_data(self.glyphs[:])
	})
	godot.override_text_server_extension_shaped_text_get_carets(c, proc(self: ^Glyphs, shaped: godot.RID, position: i64, r_caret: ^godot.CaretInfo) {
		r_caret^ = {
			leading_caret      = {{f32(position), 2}, {3, 4}},
			leading_direction  = i32(godot.TextServer_Direction.DIRECTION_LTR),
			trailing_direction = i32(godot.TextServer_Direction.DIRECTION_RTL),
		}
	})
}
