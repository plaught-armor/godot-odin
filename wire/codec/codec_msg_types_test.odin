package codec

// The message structs codecgen --message is tested on: codec_gen_msg_test.odin (seed 0x6d73),
// codec_gen_msg_seed_test.odin (0x6d74), codec_gen_msg_one_test.odin (one message, so a 0-bit id)
// and codec_gen_msg_plain_test.odin (--no-shuffle, for hand-built packets). See codec_msg_test.odin
// for the commands.

Test_Purchase :: struct {
	item:  u16    `wire:"min=0,max=999"`,
	count: u8     `wire:"min=1,max=99"`,
	price: f32    `wire:"min=0,max=10000,q=0.01"`,
	sku:   string `wire:"max=32"`,
}

Test_Chat :: struct {
	text: string `wire:"max=200"`,
	team: Test_Team,
}

Test_Item :: struct {
	team:   Test_Team,
	amount: i32 `wire:"min=-100,max=100"`,
}

// A tagged scalar in a slice goes in a one-field struct.
Test_Id :: struct {
	id: u16 `wire:"min=0,max=4095"`,
}

Test_Payload :: union {
	Test_Item,
	Test_Chat,
}

Test_Shape :: union #no_nil {
	Test_Item,
	Test_Id,
}

Test_Bulk :: struct {
	ids:     []Test_Id    `wire:"max=64"`,
	blob:    []u8         `wire:"max=3000"`,
	pos:     [3]f32       `wire:"min=-100,max=100,q=0.01,norm<=50"`,
	rot:     quaternion128 `wire:"quat=12"`,
	payload: Test_Payload `wire:"nil"`,
	need:    Test_Payload,
	shape:   Test_Shape,
	items:   [3]Test_Item,
	shapes:  []Test_Shape `wire:"max=8"`,
	flags:   bit_set[Test_Flag; u8],
	alive:   bool,
	heat:    f32,
	score:   i32,
	yaw:     f32          `wire:"min=0,max=6.2832,q=0.0016,wrap"`,
}

Test_Wrap :: struct {
	p: Test_Payload `wire:"nil"`,
	s: Test_Shape,
}
