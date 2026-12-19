package wire_bench

// The stage 1 bench row, a position and a unit: tools/codecgen writes codec_on.odin and
// codec_off.odin (shuffle off) from it:
//   ./tmp/codecgen wire/bench --out wire/bench/codec_on.odin --package wire_bench --prefix on_ --state Bench_Unit --seed 0xbe4c --import 'wire ".."'
//   ./tmp/codecgen wire/bench --out wire/bench/codec_off.odin --package wire_bench --prefix off_ --state Bench_Unit --seed 0xbe4c --no-shuffle --import 'wire ".."'
Bench_Unit :: struct {
	pos:   [3]f32 `wire:"min=-4096,max=4096,q=0.01"`,
	hp:    f32    `wire:"min=0,max=1000,q=0.1"`,
	kind:  u8,
	alive: bool,
}
