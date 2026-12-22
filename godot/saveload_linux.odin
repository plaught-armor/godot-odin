// save_write's Linux part: the directory sync after the rename.
package godot

import "core:os"
import "core:strings"
import "core:sys/linux"

// Puts the directory of the file `name` on the disk, so a rename in it survives a power cut. A
// file system that cannot sync a directory answers EINVAL: nothing more can be done there, so
// it is no error.
@(private)
save_directory_sync :: proc(name: string) -> os.Error {
	slash := strings.last_index_byte(name, '/')
	dir := name[:max(slash, 1)] if slash >= 0 else "."
	f, err := os.open(dir)
	if err != nil { return err }
	err = os.sync(f)
	if err == os.Platform_Error(linux.Errno.EINVAL) { err = nil }
	closed := os.close(f)
	return err if err != nil else closed
}
