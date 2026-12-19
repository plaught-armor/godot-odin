package wire_bench

// The stage 1 bench row, a position and a unit: tools/codecgen writes codec_on.odin and
// codec_off.odin (shuffle off) from it:
//   ./tmp/codecgen wire/bench --out wire/bench/codec_on.odin --package wire_bench --prefix on_ --state Bench_Unit --seed 0xbe4c --wire ../
//   ./tmp/codecgen wire/bench --out wire/bench/codec_off.odin --package wire_bench --prefix off_ --state Bench_Unit --seed 0xbe4c --no-shuffle --wire ../
Bench_Unit :: struct {
	pos:   [3]f32 `wire:"min=-4096,max=4096,q=0.01"`,
	hp:    f32    `wire:"min=0,max=1000,q=0.1"`,
	kind:  u8,
	alive: bool,
}

// The message bench's two messages: tools/codecgen writes codec_msg.odin from them:
//   ./tmp/codecgen wire/bench --out wire/bench/codec_msg.odin --package wire_bench --prefix msg_ --message Bench_Purchase --message Bench_World --seed 0xbe4d --wire ../
Bench_Purchase :: struct {
	item: u16 `wire:"min=0,max=4095"`,
	qty:  u8  `wire:"min=1,max=64"`,
}

Bench_Team :: enum u8 {
	Red,
	Blue,
	Green,
}

Bench_Entity :: struct {
	pos:   [3]f32 `wire:"min=-4096,max=4096,q=0.01"`,
	hp:    f32    `wire:"min=0,max=1000,q=0.1"`,
	team:  Bench_Team,
	alive: bool,
}

Bench_World :: struct {
	ents: []Bench_Entity `wire:"max=64"`,
}
