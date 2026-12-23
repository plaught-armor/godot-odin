/-
Model of the scalar lane arithmetic of wire/codec/codec.odin, and of zigzag and unzigzag in
wire/bits/bits.odin. It is written by hand: Oracle.lean ties it to the Odin code. Every
operation is on the machine type the Odin code uses, so each wraps here where it wraps there. STEPS is a value here and a compile-time constant there.
-/
namespace Lane

inductive Code | delta | wrap
deriving DecidableEq, Repr

abbrev i64 (x : UInt32) : Int64 := x.toUInt64.toInt64
abbrev u32 (x : Int64) : UInt32 := x.toUInt64.toUInt32

/-- bits.zigzag -/
def zigzag (d : Int32) : UInt32 := (d <<< 1).toUInt32 ^^^ (d >>> 31).toUInt32

/-- bits.unzigzag -/
def unzigzag (z : UInt32) : Int32 := (z >>> 1).toInt32 ^^^ -(z &&& 1).toInt32

/-- The two Wrap corrections of lane_zz and lane_pred, in i64. -/
def near64 (d : Int64) (S : UInt64) : Code → Int64
  | .delta => d
  | .wrap =>
    let d := if d > (S - 1).toInt64 / 2 then d - S.toInt64 else d
    if d < -(S / 2).toInt64 then d + S.toInt64 else d

/-- lane_zz -/
def laneZz (cur base : UInt32) (S : UInt64) (c : Code) : UInt32 :=
  zigzag (near64 (i64 cur - i64 base) S c).toInt32

/-- lane_unzz; none is ok = false -/
def laneUnzz (base z : UInt32) (S : UInt64) (c : Code) : Option UInt32 :=
  let t := i64 base + (unzigzag z).toInt64
  match c with
  | .wrap =>
    let t := t + (if t < 0 then S.toInt64 else 0)
    let t := t - (if t ≥ S.toInt64 then S.toInt64 else 0)
    some (u32 t)
  | .delta => if t < 0 || t ≥ S.toInt64 then none else some (u32 t)

/-- lane_ratio -/
def laneRatio (offset gap : UInt32) : Int64 :=
  if gap ≠ 0 then i64 ((offset <<< 16 + gap / 2) / gap) else 0

/-- Odin's %% (floored) for a positive divisor. -/
def fmod64 (a b : Int64) : Int64 := let r := a % b; if r < 0 then r + b else r
def fmod32 (a b : Int32) : Int32 := let r := a % b; if r < 0 then r + b else r

def SWEEP_STEPS : UInt64 := 33554432

/-- lane_pred -/
def lanePred (base prev : UInt32) (ratio : Int64) (S : UInt64) (c : Code) : UInt32 :=
  let d := near64 (i64 base - i64 prev) S c
  let p := i64 base + ((d * ratio + 0x8000) >>> 16)
  match c with
  | .wrap =>
    if p ≥ 0 && p < S.toInt64 then u32 p
    else if S &&& (S - 1) = 0 then u32 (p &&& (S - 1).toInt64)
    else if S ≤ SWEEP_STEPS then (fmod32 p.toInt32 S.toUInt32.toInt32).toUInt32
    else u32 (fmod64 p S.toInt64)
  | .delta => u32 (if p < 0 then 0 else if p > S.toInt64 - 1 then S.toInt64 - 1 else p)

/-- lane_near -/
def laneNear (d : Int32) (S : UInt64) : Code → Int32
  | .delta => d
  | .wrap =>
    let d := if d > (S - 1).toUInt32.toInt32 / 2 then d - S.toUInt32.toInt32 else d
    if d < -(S / 2).toUInt32.toInt32 then d + S.toUInt32.toInt32 else d

/-- One slot of lane_sweep_zz -/
def sweepZz (cur base : UInt32) (S : UInt64) (c : Code) : UInt32 :=
  zigzag (laneNear (cur.toInt32 - base.toInt32) S c)

/-- One slot of lane_sweep_pred -/
def sweepPred (base prev : UInt32) (pace : Int32) (S : UInt64) (c : Code) : UInt32 :=
  let b := base.toInt32
  let p := b + laneNear (b - prev.toInt32) S c * pace
  match c with
  | .delta => (if p < 0 then 0 else if p > S.toUInt32.toInt32 - 1 then S.toUInt32.toInt32 - 1 else p).toUInt32
  | .wrap =>
    if S &&& (S - 1) = 0 then (p &&& (S.toUInt32.toInt32 - 1)).toUInt32
    else (fmod32 p S.toUInt32.toInt32).toUInt32

end Lane
