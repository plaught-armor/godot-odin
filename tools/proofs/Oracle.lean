import LaneModel
import FlagModel
open Lane

/-
Writes what the models give for chosen and random values; lane_oracle_test.odin and flag_oracle_test.odin
compare the Odin procs with it.
usage: lean --run Oracle.lean LANE_FILE FLAG_FILE [LANE_VECTORS a step count and code]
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

def laneVectors (per : Nat) : ByteArray := Id.run do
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
  return out

/-- An `Odds` in millionths, and the rest of its limit. The first six are the defaults, by signal. -/
structure Case where
  signal : Nat
  honest : Nat
  cheat : Nat
  hourly : Nat
  hours : Nat
  signals : Nat

def cases : Array Case := #[
  ⟨0, 100000, 800000, 360, 1000, 6⟩, ⟨1, 100000, 600000, 720, 1000, 6⟩, ⟨2, 100000, 800000, 1800, 1000, 6⟩,
  ⟨3, 20000, 700000, 1800, 1000, 6⟩, ⟨4, 600000, 970000, 900, 1000, 6⟩, ⟨5, 300000, 800000, 60, 1000, 6⟩,
  ⟨1, 1000, 999000, 60, 1, 1⟩, ⟨0, 500000, 550000, 3600, 10, 1⟩, ⟨2, 100000, 200000, 2, 1, 1⟩, ⟨5, 900000, 999000, 60, 100000, 6⟩]

/-- The least K in millionths for which `honest_flags` holds: K * K - K ≥ trials * (cheat - honest). -/
def leastK (c : Case) : Nat := Id.run do
  let need := c.hourly * c.hours * c.signals * (c.cheat - c.honest) * 1000000
  let mut k := 1 <<< 32
  for i in [0:32] do
    let less := k - (1 <<< (31 - i))
    if less ≥ 1000000 ∧ need ≤ less * less - less * 1000000 then k := less
  return k

def lnNat (n : Nat) : Float :=
  let e := n.log2 - 60
  (n >>> e).toFloat.log + e.toFloat * (2 : Float).log

/-- The model's scores and flags over random trials, exact but for the logarithm written. -/
def flagVectors (runs trials : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  let mut seed : UInt64 := 2
  for c in cases do
    let k := leastK c
    let honest : Rat := c.honest / 1000000
    let cheat : Rat := c.cheat / 1000000
    let K : Rat := k / 1000000
    let s : Flag.Signal := ⟨honest, cheat / honest, (1 - cheat) / (1 - honest), K * K, K⟩
    for run in [0:runs] do
      -- From an honest player's hits to a cheat's.
      let chance := c.honest + (c.cheat - c.honest) * (run % 8) / 7
      let mut score : Rat := 1
      let mut raised := 0
      for i in [0:trials] do
        let (s1, r) := next seed
        seed := s1
        let hit := r.toNat % 1000000 < chance
        let (left, flag) := Flag.after s score (if hit then s.a else s.b)
        score := left
        raised := raised + (if flag = 1 then 1 else 0)
        for x in #[c.signal, c.honest, c.cheat, c.hourly, c.hours, c.signals, k, i, if hit then 1 else 0, raised,
            ((lnNat score.num.toNat - lnNat score.den) * 1000000).toUInt32.toNat] do
          out := push32 out x.toUInt32
  return out

def main (args : List String) : IO Unit := do
  let lane := laneVectors ((args[2]?.bind String.toNat?).getD 4000)
  let flag := flagVectors 24 250
  IO.FS.writeBinFile args[0]! lane
  IO.FS.writeBinFile args[1]! flag
  IO.println s!"{lane.size / 60} lane vectors, {flag.size / 44} trials"
