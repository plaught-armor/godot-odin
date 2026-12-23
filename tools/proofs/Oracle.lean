import LaneModel
open Lane

/-
Writes what the model gives for chosen and random values; lane_oracle_test.odin compares the Odin procs with it.
usage: lean --run Oracle.lean FILE [VECTORS a step count and code]
-/

/-- STEPS the Odin side is compiled for, in the same order there. -/
def stepsList : Array UInt64 := #[2, 3, 5, 256, 1000, 1024, 3927, 819201, 33554431, 33554432, 33554433, 1073741824,
  2147483647, 2147483648, 2147483649, 4294967296]

def next (s : UInt64) : UInt64 × UInt64 :=
  let s := s + 0x9e3779b97f4a7c15
  let z := (s ^^^ (s >>> 30)) * 0xbf58476d1ce4e5b9
  let z := (z ^^^ (z >>> 27)) * 0x94d049bb133111eb
  (s, z ^^^ (z >>> 31))

def push32 (b : ByteArray) (x : UInt32) : ByteArray :=
  (((b.push x.toUInt8).push (x >>> 8).toUInt8).push (x >>> 16).toUInt8).push (x >>> 24).toUInt8

def main (args : List String) : IO Unit := do
  let per := (args[1]?.bind String.toNat?).getD 4000
  let mut out := ByteArray.empty
  let mut seed : UInt64 := 1
  for h : si in [0:stepsList.size] do
    let S := stepsList[si]
    let edges : Array UInt64 := #[0, 1, S/2 - 1, S/2, S/2 + 1, S - 2, S - 1].map (· % S)
    for c in (if S ≤ 2147483648 then [Code.delta, Code.wrap] else [Code.wrap]) do
      for i in [0:per] do
        let (s1, a) := next seed; let (s2, b) := next s1; let (s3, v) := next s2; let (s4, r) := next s3; let (s5, q) := next s4
        seed := s5
        let grid := i < 343
        let cur := (if grid then edges[i % 7]! else a % S).toUInt32
        let base := (if grid then edges[i / 7 % 7]! else b % S).toUInt32
        let prev := (if grid then edges[i / 49]! else v % S).toUInt32
        let pace := if grid then (if i % 2 = 0 then 63 else 1) else (r % 64).toUInt32
        let ratio := if grid || r >>> 60 < 8 then pace <<< 16 else (r >>> 20).toUInt32 % (63 * 65536 + 1)
        let zin := (q % S).toUInt32
        let zz := laneZz cur base S c
        let un := laneUnzz base zz S c
        let uh := laneUnzz base zin S c
        let sweeps := S ≤ SWEEP_STEPS
        for x in #[si.toUInt32, if c = .wrap then 1 else 0, cur, base, prev, ratio, zin,
            zz, un.getD 0, if un.isSome then 1 else 0, uh.getD 0, if uh.isSome then 1 else 0,
            lanePred base prev (i64 ratio) S c,
            if sweeps then sweepZz cur base S c else 0,
            if sweeps then sweepPred base prev (ratio >>> 16).toInt32 S c else 0] do
          out := push32 out x
  IO.FS.writeBinFile args[0]! out
  IO.println s!"{out.size / 60} vectors"
