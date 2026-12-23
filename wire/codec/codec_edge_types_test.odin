package codec

// Structs at the edges of what codecgen's tags take, the same fields in a snapshot, an input and a
// message: codec_gen_edge_test.odin, not shuffled, so a test can splice packets by hand.

Edge_Row :: struct {
	rot:  quaternion128 `wire:"quat=3"`,
	turn: f32 `wire:"min=0,max=6.2831855,q=0.01,wrap"`, // 628.3 steps of q
	part: f32 `wire:"min=0,max=1,q=0.6"`, // 1.7
	low:  f32 `wire:"min=-3.1,max=0,q=0.6"`, // 5.2, and 3.1 / 6 * 6 rounds past 3.1
	dip:  f32 `wire:"min=-0.3,max=0,q=0.1"`, // 3, and 0.1 * 3 rounds past 0.3
	b:    u8  `wire:"min=0,max=255"`, // every integer type at its limits
	sb:   i8  `wire:"min=-128,max=127"`,
	h:    u16 `wire:"min=0,max=65535"`,
	sh:   i16 `wire:"min=-32768,max=32767"`,
	w:    u32 `wire:"min=0,max=4294967295"`,
	sw:   i32 `wire:"min=-2147483648,max=2147483647"`,
	d:    u64 `wire:"min=9007199254740000,max=9007199254740991"`, // to 2^53 - 1
	sd:   i64 `wire:"min=-9007199254740991,max=-9007199254740000"`,
	e:    u64 `wire:"min=0,max=1000"`,
	se:   i64 `wire:"min=9007199254740000,max=9007199254740991"`,
	raw:  f32, // sent as its bits, NaN and infinity never
}

Edge_Input :: struct {
	rot:  quaternion128 `wire:"quat=3"`,
	turn: f32 `wire:"min=0,max=6.2831855,q=0.01,wrap"`, // 628.3 steps of q
	part: f32 `wire:"min=0,max=1,q=0.6"`, // 1.7
	low:  f32 `wire:"min=-3.1,max=0,q=0.6"`, // 5.2, and 3.1 / 6 * 6 rounds past 3.1
	dip:  f32 `wire:"min=-0.3,max=0,q=0.1"`, // 3, and 0.1 * 3 rounds past 0.3
	b:    u8  `wire:"min=0,max=255"`, // every integer type at its limits
	sb:   i8  `wire:"min=-128,max=127"`,
	h:    u16 `wire:"min=0,max=65535"`,
	sh:   i16 `wire:"min=-32768,max=32767"`,
	w:    u32 `wire:"min=0,max=4294967295"`,
	sw:   i32 `wire:"min=-2147483648,max=2147483647"`,
	d:    u64 `wire:"min=9007199254740000,max=9007199254740991"`, // to 2^53 - 1
	sd:   i64 `wire:"min=-9007199254740991,max=-9007199254740000"`,
	e:    u64 `wire:"min=0,max=1000"`,
	se:   i64 `wire:"min=9007199254740000,max=9007199254740991"`,
	raw:  f32, // sent as its bits, NaN and infinity never
}

Edge_Note :: struct {
	rot:  quaternion128 `wire:"quat=3"`,
	turn: f32 `wire:"min=0,max=6.2831855,q=0.01,wrap"`, // 628.3 steps of q
	part: f32 `wire:"min=0,max=1,q=0.6"`, // 1.7
	low:  f32 `wire:"min=-3.1,max=0,q=0.6"`, // 5.2, and 3.1 / 6 * 6 rounds past 3.1
	dip:  f32 `wire:"min=-0.3,max=0,q=0.1"`, // 3, and 0.1 * 3 rounds past 0.3
	b:    u8  `wire:"min=0,max=255"`, // every integer type at its limits
	sb:   i8  `wire:"min=-128,max=127"`,
	h:    u16 `wire:"min=0,max=65535"`,
	sh:   i16 `wire:"min=-32768,max=32767"`,
	w:    u32 `wire:"min=0,max=4294967295"`,
	sw:   i32 `wire:"min=-2147483648,max=2147483647"`,
	d:    u64 `wire:"min=9007199254740000,max=9007199254740991"`, // to 2^53 - 1
	sd:   i64 `wire:"min=-9007199254740991,max=-9007199254740000"`,
	e:    u64 `wire:"min=0,max=1000"`,
	se:   i64 `wire:"min=9007199254740000,max=9007199254740991"`,
	raw:  f32, // sent as its bits, NaN and infinity never
}

// Fixed width, so its put and get have a fast path. On its own it is too short for the fast get.
// Raw floats of a distinct type, in both messages.
Edge_Meters :: distinct f32

Edge_Pair :: struct {
	a: Edge_Meters,
	n: u8,
	b: Edge_Meters,
}

// The 64 bit integers again, in a message with a fast put.
Edge_Far :: struct {
	d:  u64 `wire:"min=9007199254740000,max=9007199254740991"`,
	sd: i64 `wire:"min=-9007199254740991,max=-9007199254740000"`,
	e:  u64 `wire:"min=0,max=1000"`,
	se: i64 `wire:"min=9007199254740000,max=9007199254740991"`,
}

Edge_Heat :: struct {
	pair: Edge_Pair,
	many: []Edge_Pair `wire:"max=4"`,
	one:  f32,
	rest: []Edge_Meters `wire:"max=3"`,
}

// Ranged floats and bytes of a distinct type, in a message that takes the fast put and get and in
// one that does not.
Edge_Reach :: struct {
	at:  Edge_Meters    `wire:"min=0,max=100,q=0.5"`,
	way: [3]Edge_Meters `wire:"min=-1,max=1,q=0.25"`,
	n:   u32,
}

Edge_Byte :: distinct u8

Edge_Trail :: struct {
	reach: Edge_Reach,
	marks: []Edge_Byte `wire:"max=3"`,
}
