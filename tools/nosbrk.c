// LD_PRELOAD shim for the render tests: fails every call to the public sbrk.
//
// Godot builds its bundled SDL without HAVE_MALLOC (drivers/sdl/SDL_build_config_private.h), so
// SDL allocates through its own dlmalloc, which grows and trims the brk heap through sbrk while
// glibc malloc does the same under a different lock. Their check-then-sbrk sequences interleave
// and the two allocators hand out the same memory: render runs crash about one in 50 to 250, in
// SDL's event queue or in whatever thread next writes the overlap. With sbrk failing, dlmalloc
// falls back to mmap. glibc malloc calls its internal __sbrk, which this does not replace, so it
// keeps the brk heap to itself.
#include <errno.h>
#include <stdint.h>

void *sbrk(intptr_t increment) {
	(void)increment;
	errno = ENOMEM;
	return (void *)-1;
}
