package replay

// The structs of this package's tests; codec_gen_test.odin is generated from them, from the repo
// root (example/build.sh checks that it is current):
//   odin run tools/codecgen -- wire/replay --out wire/replay/codec_gen_test.odin --package replay \
//       --wire ../ --prefix rep_ --state Rep_Ship --state Rep_Mine --input Rep_Move \
//       --input Rep_Fire --seed 0x5e1a

Rep_Ship :: struct {
	pos: [3]f32 `wire:"min=-4096,max=4096,q=0.01"`,
	hp:  u16    `wire:"min=0,max=1000"`,
}

Rep_Mine :: struct {
	armed: bool,
}

Rep_Move :: struct {
	yaw:  f32 `wire:"min=0,max=6.2832,q=0.0016,wrap"`,
	keys: u8,
}

Rep_Fire :: struct {
	on: bool,
}
