// MD5 and SHA-1 compression, for the String hash methods. Odin's `core:crypto/legacy` versions
// measured slower than the engine's own on a short line (138 and 200 ns against 121), so these
// are written out here; SHA-256 comes from `core:crypto/sha2`, which beat the engine.
//
// Each is compiled twice. For the baseline x86-64 target LLVM writes every 32-bit rotate as
// `shld r, r, imm`, slow on AMD's Zen cores: a 64-byte block took 80 ns for MD5 and 112 ns for
// SHA-1 on a Ryzen 7700X. With BMI1 and BMI2 it writes `rorx` and `andn`, and the same blocks take
// 76 and 63 ns, where the engine's take about 110 and 90. The CPU's features pick the copy at run
// time, as `core:crypto/sha2` picks its SHA-NI code.
package godot

import "base:intrinsics"
import "core:math/bits"
import "core:sys/info"

// MD5's sine-derived round constants, RFC 1321.
@(private, rodata)
MD5_K := [64]u32 {
	0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
	0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
	0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
	0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
	0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
	0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
	0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
	0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
}

// MD5's rotation of each step, RFC 1321.
@(private, rodata)
MD5_S := [64]uint {
	7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
	5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
	4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
	6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
}

// MD5's starting state, RFC 1321.
@(private) MD5_INIT :: [4]u32{0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476}

// SHA-1's starting state, FIPS 180-4.
@(private) SHA1_INIT :: [5]u32{0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0}

// The CPU features the faster copies of `md5_blocks` and `sha1_blocks` are compiled for.
@(private) DIGEST_FEATURES :: info.CPU_Features{.bmi1, .bmi2}

// Folds each 64-byte block of `data`, whose length is a multiple of 64, into MD5 state `h`.
@(private)
md5_blocks :: proc "contextless" (h: ^[4]u32, data: []u8) {
	if info.cpu_features() >= DIGEST_FEATURES { md5_blocks_bmi(h, data) } else { md5_blocks_base(h, data) }
}

@(private, enable_target_feature = "bmi,bmi2")
md5_blocks_bmi :: proc "contextless" (h: ^[4]u32, data: []u8) { md5_fold(h, data) }

@(private)
md5_blocks_base :: proc "contextless" (h: ^[4]u32, data: []u8) { md5_fold(h, data) }

// The body of `md5_blocks`, inlined into each copy so each compiles for its own features.
@(private)
md5_fold :: #force_inline proc "contextless" (h: ^[4]u32, data: []u8) #no_bounds_check {
	for off := 0; off + 64 <= len(data); off += 64 {
		m: [16]u32
		for i in 0 ..< 16 { m[i] = u32(intrinsics.unaligned_load((^u32le)(&data[off + 4 * i]))) }
		a, b, c, d := h[0], h[1], h[2], h[3]
		#unroll for i in 0 ..< 64 {
			g: int
			if i < 16 {
				g = i
			} else if i < 32 {
				g = (5 * i + 1) % 16
			} else if i < 48 {
				g = (3 * i + 5) % 16
			} else {
				g = (7 * i) % 16
			}
			// The terms that do not wait on the last step's `b`, summed while it is made.
			x := a + MD5_K[i] + m[g]
			f: u32
			if i < 16 {
				f = d ~ (b & (c ~ d))
			} else if i < 32 {
				f = (d & b) + (~d & c)
			} else if i < 48 {
				f = b ~ (c ~ d)
			} else {
				f = c ~ (b | ~d)
			}
			a, d, c = d, c, b
			b += bits.rotate_left32(x + f, int(MD5_S[i]))
		}
		h[0] += a
		h[1] += b
		h[2] += c
		h[3] += d
	}
}

// Folds each 64-byte block of `data`, whose length is a multiple of 64, into SHA-1 state `h`.
@(private)
sha1_blocks :: proc "contextless" (h: ^[5]u32, data: []u8) {
	if info.cpu_features() >= DIGEST_FEATURES { sha1_blocks_bmi(h, data) } else { sha1_blocks_base(h, data) }
}

@(private, enable_target_feature = "bmi,bmi2")
sha1_blocks_bmi :: proc "contextless" (h: ^[5]u32, data: []u8) { sha1_fold(h, data) }

@(private)
sha1_blocks_base :: proc "contextless" (h: ^[5]u32, data: []u8) { sha1_fold(h, data) }

// The body of `sha1_blocks`, inlined into each copy so each compiles for its own features.
@(private)
sha1_fold :: #force_inline proc "contextless" (h: ^[5]u32, data: []u8) #no_bounds_check {
	for off := 0; off + 64 <= len(data); off += 64 {
		w: [80]u32
		for i in 0 ..< 16 { w[i] = u32(intrinsics.unaligned_load((^u32be)(&data[off + 4 * i]))) }
		#unroll for i in 16 ..< 80 { w[i] = bits.rotate_left32(w[i - 3] ~ w[i - 8] ~ w[i - 14] ~ w[i - 16], 1) }
		a, b, c, d, e := h[0], h[1], h[2], h[3], h[4]
		#unroll for i in 0 ..< 20 {
			t := bits.rotate_left32(a, 5) + (d ~ (b & (c ~ d))) + e + 0x5a827999 + w[i]
			e, d, c, b, a = d, c, bits.rotate_left32(b, 30), a, t
		}
		#unroll for i in 20 ..< 40 {
			t := bits.rotate_left32(a, 5) + (b ~ c ~ d) + e + 0x6ed9eba1 + w[i]
			e, d, c, b, a = d, c, bits.rotate_left32(b, 30), a, t
		}
		#unroll for i in 40 ..< 60 {
			t := bits.rotate_left32(a, 5) + ((b & c) | (d & (b | c))) + e + 0x8f1bbcdc + w[i]
			e, d, c, b, a = d, c, bits.rotate_left32(b, 30), a, t
		}
		#unroll for i in 60 ..< 80 {
			t := bits.rotate_left32(a, 5) + (b ~ c ~ d) + e + 0xca62c1d6 + w[i]
			e, d, c, b, a = d, c, bits.rotate_left32(b, 30), a, t
		}
		h[0] += a
		h[1] += b
		h[2] += c
		h[3] += d
		h[4] += e
	}
}
