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

// A wide row for the owned-ops bound (snap_owned_bound): many lanes and fields, most of them
// full width. codec_gen_wide_test.odin, with Test_Unit.
Test_Wide :: struct {
	p0, p1, p2, p3: [3]f32 `wire:"min=-100000,max=100000,q=0.0001"`,
	r0, r1:         quaternion128 `wire:"quat=15"`,
	h0, h1, h2, h3: f32,
	h4, h5, h6, h7: f32,
	s0, s1, s2, s3: i32,
	s4, s5, s6, s7: i32,
	team:           Test_Team,
	flags:          bit_set[Test_Flag; u8],
	alive:          bool,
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
