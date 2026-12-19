#+build !linux
// The multibyte conversions in house (multibyte.odin) are Linux-only: they call the C library's
// iconv. Other targets take the engine's methods and get this empty cache, so `Call_Thread` keeps
// one shape.
package godot

@(private)
Iconv_Cache :: struct {}
