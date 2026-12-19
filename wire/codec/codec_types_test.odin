package codec

// The synced structs of the wire tests and the bench: tools/codecgen writes codec_gen_test.odin from
// them (see codec_test.odin for the command). One of every field form.

Test_Team :: enum u8 {
	Red,
	Blue,
	Green,
}

Test_Flag :: enum {
	Shield,
	Boost,
	Cloak,
	Docked,
	Stunned,
}

Test_Ship :: struct {
	pos:   [3]f32                `wire:"min=-4096,max=4096,q=0.01"`,
	rot:   quaternion128         `wire:"quat=10"`,
	vel:   [3]f32                `wire:"min=-40,max=40,q=0.01"`,
	hp:    u16                   `wire:"min=0,max=1000"`,
	team:  Test_Team,
	flags: bit_set[Test_Flag; u8],
	alive: bool,
	heat:  f32,
	score: i32,
	yaw:   f32                   `wire:"min=0,max=6.2832,q=0.0016,wrap"`,
}

// The stage 1 bench row: pos and a Unit.
Test_Unit :: struct {
	pos:   [3]f32 `wire:"min=-4096,max=4096,q=0.01"`,
	hp:    f32    `wire:"min=0,max=1000,q=0.1"`,
	kind:  u8,
	alive: bool,
}

Test_Move :: struct {
	stick: [2]f32 `wire:"min=-1,max=1,q=0.008,norm<=1"`,
	yaw:   f32    `wire:"min=0,max=6.2832,q=0.0016,wrap"`,
	keys:  bit_set[Test_Flag; u16],
}

Test_Aim :: struct {
	target: u16 `wire:"min=0,max=4095"`,
	fire:   bool,
}
