package codec

// Structs at the edges of what codecgen's tags take, the same fields in a snapshot, an input and a
// message: codec_gen_edge_test.odin, not shuffled, so a test can splice packets by hand.

Edge_Row :: struct {
	rot:  quaternion128 `wire:"quat=3"`,
	turn: f32 `wire:"min=0,max=6.2831855,q=0.01,wrap"`, // 628.3 steps of q
	part: f32 `wire:"min=0,max=1,q=0.6"`, // 1.7
	low:  f32 `wire:"min=-3.1,max=0,q=0.6"`, // 5.2, and 3.1 / 6 * 6 rounds past 3.1
	dip:  f32 `wire:"min=-0.3,max=0,q=0.1"`, // 3, and 0.1 * 3 rounds past 0.3
}

Edge_Input :: struct {
	rot:  quaternion128 `wire:"quat=3"`,
	turn: f32 `wire:"min=0,max=6.2831855,q=0.01,wrap"`, // 628.3 steps of q
	part: f32 `wire:"min=0,max=1,q=0.6"`, // 1.7
	low:  f32 `wire:"min=-3.1,max=0,q=0.6"`, // 5.2, and 3.1 / 6 * 6 rounds past 3.1
	dip:  f32 `wire:"min=-0.3,max=0,q=0.1"`, // 3, and 0.1 * 3 rounds past 0.3
}

Edge_Note :: struct {
	rot:  quaternion128 `wire:"quat=3"`,
	turn: f32 `wire:"min=0,max=6.2831855,q=0.01,wrap"`, // 628.3 steps of q
	part: f32 `wire:"min=0,max=1,q=0.6"`, // 1.7
	low:  f32 `wire:"min=-3.1,max=0,q=0.6"`, // 5.2, and 3.1 / 6 * 6 rounds past 3.1
	dip:  f32 `wire:"min=-0.3,max=0,q=0.1"`, // 3, and 0.1 * 3 rounds past 0.3
}
