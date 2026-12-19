#+build !linux, !amd64
// Coroutines (coroutine.odin) and the await built on them are Linux amd64 only: they switch
// stacks with amd64 machine code and map the stacks with POSIX mmap. Other targets have no
// coroutines, so unload has none to close.
package godot

@(private)
coroutine_close :: proc "contextless" () {}
