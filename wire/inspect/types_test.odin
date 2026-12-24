package inspect

// The structs of this package's tests; codec_gen_test.odin is generated from them, from the repo
// root (example/build.sh checks that it is current):
//   odin run tools/codecgen -- wire/inspect --out wire/inspect/codec_gen_test.odin --package inspect \
//       --wire ../ --prefix cap_ --state Cap_Ship --state Cap_Mine --input Cap_Move \
//       --message Cap_Buy --message Cap_Say --seed 0xca9e

Cap_Ship :: struct {
	pos: [3]f32 `wire:"min=-4096,max=4096,q=0.01"`,
	hp:  u16    `wire:"min=0,max=1000"`,
}

Cap_Mine :: struct {
	armed: bool,
}

Cap_Move :: struct {
	yaw:  f32 `wire:"min=0,max=6.2832,q=0.0016,wrap"`,
	keys: u8,
}

Cap_Buy :: struct {
	item: u16 `wire:"min=0,max=999"`,
}

Cap_Say :: struct {
	text: string `wire:"max=2000"`,
}
