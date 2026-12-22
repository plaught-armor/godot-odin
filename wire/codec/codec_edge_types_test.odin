package codec

// Structs at the edges of what codecgen's tags take, the same fields in a snapshot, an input and a
// message: codec_gen_edge_test.odin, not shuffled, so a test can splice packets by hand.

Edge_Row :: struct {
	rot: quaternion128 `wire:"quat=3"`,
}

Edge_Input :: struct {
	rot: quaternion128 `wire:"quat=3"`,
}

Edge_Note :: struct {
	rot: quaternion128 `wire:"quat=3"`,
}
