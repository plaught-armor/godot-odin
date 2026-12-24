package misc

import "core:math"
import "core:mem"
import gde "repo:gdextension"
import "repo:godot"

//@ docs/getting-started.md 4 all

//@ docs/getting-started.md 5 decls

static_class :: proc() {
//@ docs/getting-started.md 5 body
}

engine_calls :: proc(node: godot.Node) {
//@ docs/getting-started.md 6 body
	_, _ = count, engine
}

scene_path :: proc(self: ^Walker) {
//@ docs/getting-started.md 7 body
	_ = sprite
}

//@ docs/getting-started.md 8 decls

init_with_editor :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
//@ docs/getting-started.md 8 body
}

init_with_docs :: proc "c" (gpa: gde.InterfaceGetProcAddress, lib: gde.ClassLibraryPtr, init: ^gde.Initialization) -> gde.Bool {
//@ docs/getting-started.md 9 body
}

//@ docs/api/audio.md 1 decls

audio :: proc() {
//@ docs/api/audio.md 1 body
}

//@ docs/api/audio.md 2 all

//@ docs/api/compute.md 1 all

compute :: proc(rd: godot.RenderingDevice, shader: struct {rid: godot.RID}, set: godot.RID, groups: i64, constants: godot.TypedArray(godot.RDPipelineSpecializationConstant)) {
//@ docs/api/compute.md 2 body
}

ping :: proc(self: ^Walker, n: i64) {}

rpcs :: proc(c: ^godot.Class(Walker)) {
//@ docs/api/core.md 1 body
}

rpc_send :: proc(self: ^Walker) {
//@ docs/api/core.md 2 body
}

calls_by_name :: proc(self: ^Walker, door, shape: godot.Node, tween: godot.Tween) {
//@ docs/api/core.md 3 body
}

//@ docs/api/core.md 4 decls

callables :: proc() {
//@ docs/api/core.md 4 body
	_ = c
}

//@ docs/api/core.md 5 all

scene_path_again :: proc(self: ^Walker) {
//@ docs/api/core.md 6 body
	_ = sprite
}

pools :: proc(spawn_at: godot.Vector2, delta: f64) {
//@ docs/api/runtime.md 1 body
}

Kind :: enum u8 {None, Walker}
Rules :: struct {n: i64}
stats_pod: godot.Pod(Stats)
rules_pod: godot.Pod(Rules)

//@ docs/api/saveload.md 1 all

//@ docs/api/saveload.md 2 decls

save_and_load :: proc(world: World) {
	world := world
//@ docs/api/saveload.md 2 body
	_, _ = report, ok
}

//@ docs/api/saveload.md 3 all

quaternion_product :: proc() {
//@ docs/api/values.md 1 body
	_ = turn
}
