import LaneModel
namespace Lane

theorem bmod64 {x : Int} (h : -2^63 ≤ x) (h' : x < 2^63) : x.bmod (2^64) = x := by
  rw [Int.bmod_def]; omega
theorem bmod32 {x : Int} (h : -2^31 ≤ x) (h' : x < 2^31) : x.bmod (2^32) = x := by
  rw [Int.bmod_def]; omega

theorem toInt_i64 (x : UInt32) : (i64 x).toInt = x.toNat := by
  have h := x.toNat_lt
  have e : (i64 x).toInt = (x.toUInt64.toNat : Int).bmod (2^64) := by
    rw [← Int64.toInt_toBitVec, BitVec.toInt_eq_toNat_bmod]; rfl
  rw [e, UInt32.toNat_toUInt64, bmod64] <;> omega

theorem toInt_toInt64 {S : UInt64} (h : S.toNat < 2^63) : S.toInt64.toInt = S.toNat := by
  have e : S.toInt64.toInt = (S.toNat : Int).bmod (2^64) := by
    rw [← Int64.toInt_toBitVec, BitVec.toInt_eq_toNat_bmod]; rfl
  rw [e, bmod64] <;> omega

theorem toInt_toInt32 {x : UInt32} (h : x.toNat < 2^31) : x.toInt32.toInt = x.toNat := by
  have e : x.toInt32.toInt = (x.toNat : Int).bmod (2^32) := by
    rw [← Int32.toInt_toBitVec, BitVec.toInt_eq_toNat_bmod]; rfl
  rw [e, bmod32] <;> omega

/-- u32 of an i64 keeps the low 32 bits. -/
theorem toNat_u32 (x : Int64) : ((u32 x).toNat : Int) = x.toInt % 2^32 := by
  have e : (u32 x).toNat = x.toBitVec.toNat % 2^32 := by
    simp [u32, UInt64.toNat_toUInt32]; rfl
  have t := BitVec.toInt_eq_toNat_cond x.toBitVec
  rw [Int64.toInt_toBitVec] at t
  have l := x.toBitVec.isLt
  split at t <;> omega

theorem toNat_toUInt32 (x : Int32) : (x.toUInt32.toNat : Int) = x.toInt % 2^32 := by
  have e : x.toUInt32.toNat = x.toBitVec.toNat := rfl
  have t := BitVec.toInt_eq_toNat_cond x.toBitVec
  rw [Int32.toInt_toBitVec] at t
  have l := x.toBitVec.isLt
  split at t <;> omega

theorem bv_sar31 (d : BitVec 32) : d.sshiftRight 31 = if d.toInt < 0 then BitVec.allOnes 32 else 0#32 := by
  have l := BitVec.toInt_lt (x := d); have g := BitVec.le_toInt (x := d)
  apply BitVec.eq_of_toInt_eq
  rw [BitVec.toInt_sshiftRight, Int.shiftRight_eq_div_pow]
  split
  · rw [show (BitVec.allOnes 32).toInt = -1 from by decide]; omega
  · rw [show (0#32).toInt = 0 from by decide]; omega

theorem toNat_zigzag (d : Int32) :
    ((zigzag d).toNat : Int) = if d.toInt < 0 then -2 * d.toInt - 1 else 2 * d.toInt := by
  have e : (zigzag d).toNat = ((d.toBitVec <<< 1) ^^^ (d.toBitVec.sshiftRight 31)).toNat := by
    simp [zigzag]; rfl
  have t := BitVec.toInt_eq_toNat_cond d.toBitVec
  have l := d.toBitVec.isLt
  rw [e, bv_sar31, ← Int32.toInt_toBitVec]
  split
  · rw [BitVec.xor_allOnes, BitVec.toNat_not, BitVec.toNat_shiftLeft, Nat.shiftLeft_eq]
    split at t <;> omega
  · rw [BitVec.xor_zero, BitVec.toNat_shiftLeft, Nat.shiftLeft_eq]
    split at t <;> omega

theorem toInt_unzigzag (z : UInt32) :
    (unzigzag z).toInt = if z.toNat % 2 = 1 then -((z.toNat : Int) / 2) - 1 else (z.toNat : Int) / 2 := by
  have e : (unzigzag z).toInt = ((z.toBitVec >>> 1) ^^^ -(z.toBitVec &&& 1#32)).toInt := by
    rw [← Int32.toInt_toBitVec]; simp [unzigzag]
  have l := z.toNat_lt
  have hn : z.toBitVec.toNat = z.toNat := rfl
  have ha : (z.toBitVec &&& 1#32) = BitVec.ofNat 32 (z.toNat % 2) := by
    apply BitVec.eq_of_toNat_eq
    simp [BitVec.toNat_and, Nat.and_one_is_mod, hn]; omega
  rw [e, ha]
  rcases Nat.mod_two_eq_zero_or_one z.toNat with h | h
  · rw [h, show -(BitVec.ofNat 32 0) = 0#32 from by decide, BitVec.xor_zero, BitVec.toInt_eq_toNat_cond,
      BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow, hn]
    split <;> split <;> omega
  · rw [h, show -(BitVec.ofNat 32 1) = BitVec.allOnes 32 from by decide, BitVec.xor_allOnes,
      BitVec.toInt_eq_toNat_cond, BitVec.toNat_not, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow, hn]
    split <;> split <;> omega

theorem unzigzag_zigzag (d : Int32) : unzigzag (zigzag d) = d := by
  apply Int32.toInt_inj.mp
  have h := toNat_zigzag d
  rw [toInt_unzigzag]
  split at h <;> split <;> omega

/-- The Wrap corrections on whole numbers. -/
def nearI (d S : Int) : Code → Int
  | .delta => d
  | .wrap =>
    let d := if d > (S - 1) / 2 then d - S else d
    if d < -(S / 2) then d + S else d

theorem toNat_pred {S : UInt64} (h : 1 ≤ S.toNat) : (S - 1).toNat = S.toNat - 1 := by
  rw [UInt64.toNat_sub_of_le]; rfl
  exact UInt64.le_iff_toNat_le.mpr h

theorem toNat_half (S : UInt64) : (S / 2).toNat = S.toNat / 2 := by
  rw [UInt64.toNat_div]; rfl

theorem toInt_near64 {d : Int64} {S : UInt64} {c : Code} (h1 : 1 ≤ S.toNat) (h2 : S.toNat ≤ 2^32)
    (l : -(S.toNat : Int) < d.toInt) (g : d.toInt < S.toNat) :
    (near64 d S c).toInt = nearI d.toInt S.toNat c := by
  cases c
  · rfl
  · have hS : S.toInt64.toInt = S.toNat := toInt_toInt64 (by omega)
    have hp : ((S - 1).toInt64 / 2).toInt = ((S.toNat : Int) - 1) / 2 := by
      rw [Int64.toInt_div, toInt_toInt64 (by rw [toNat_pred h1]; omega), toNat_pred h1,
        show (2 : Int64).toInt = 2 from by decide, Int.tdiv_eq_ediv_of_nonneg (by omega), bmod64] <;> omega
    have hh : (-(S / 2).toInt64).toInt = -((S.toNat : Int) / 2) := by
      rw [Int64.toInt_neg, toInt_toInt64 (by rw [toNat_half]; omega), toNat_half, bmod64] <;> omega
    have hd : (if d > (S - 1).toInt64 / 2 then d - S.toInt64 else d).toInt =
        if d.toInt > ((S.toNat : Int) - 1) / 2 then d.toInt - S.toNat else d.toInt := by
      simp only [gt_iff_lt, Int64.lt_iff_toInt_lt, hp]
      split
      · rw [Int64.toInt_sub, hS, bmod64] <;> omega
      · rfl
    simp only [near64, nearI]
    rw [← hd]
    generalize (if d > (S - 1).toInt64 / 2 then d - S.toInt64 else d) = e at hd
    simp only [Int64.lt_iff_toInt_lt, hh]
    split
    · rw [Int64.toInt_add, hS, bmod64] <;> split at hd <;> omega
    · rfl

theorem toInt_diff (a b : UInt32) : (i64 a - i64 b).toInt = (a.toNat : Int) - b.toNat := by
  have := a.toNat_lt; have := b.toNat_lt
  rw [Int64.toInt_sub, toInt_i64, toInt_i64, bmod64] <;> omega

/-- What nearI leaves: the same residue, in half a turn either way. -/
theorem nearI_wrap {d S : Int} (l : -S < d) (g : d < S) :
    -(S / 2) ≤ nearI d S .wrap ∧ nearI d S .wrap ≤ (S - 1) / 2 ∧
    (nearI d S .wrap = d ∨ nearI d S .wrap = d - S ∨ nearI d S .wrap = d + S) := by
  simp only [nearI]; split <;> split <;> omega

/-- The widest STEPS lane_zz codes without loss: a Delta difference must fit an i32. -/
def maxSteps : Code → Nat
  | .delta => 2^31
  | .wrap => 2^32

/-- The code lane_zz writes, on whole numbers. -/
theorem toNat_laneZz {cur base : UInt32} {S : UInt64} {c : Code} (h : S.toNat ≤ maxSteps c)
    (hc : cur.toNat < S.toNat) (hb : base.toNat < S.toNat) :
    let d := nearI ((cur.toNat : Int) - base.toNat) S.toNat c
    ((laneZz cur base S c).toNat : Int) = if d < 0 then -2 * d - 1 else 2 * d := by
  intro d
  have hm : maxSteps c ≤ 2^32 := by cases c <;> decide
  have hd : (near64 (i64 cur - i64 base) S c).toInt = d := by
    rw [toInt_near64 (by omega) (by omega) (by rw [toInt_diff]; omega) (by rw [toInt_diff]; omega), toInt_diff]
  have hr : -2^31 ≤ d ∧ d < 2^31 := by
    cases c
    · simp only [maxSteps] at h; simp only [d, nearI]; omega
    · have := nearI_wrap (d := (cur.toNat : Int) - base.toNat) (S := S.toNat) (by omega) (by omega)
      simp only [maxSteps] at h; simp only [d]; omega
  rw [laneZz, toNat_zigzag, Int64.toInt_toInt32, hd, bmod32 hr.1 hr.2]

theorem toInt_base_add {b z : UInt32} :
    (i64 b + (unzigzag z).toInt64).toInt = (b.toNat : Int) + (unzigzag z).toInt := by
  have := b.toNat_lt
  have l := Int32.toInt_lt (unzigzag z); have g := Int32.le_toInt (unzigzag z)
  rw [Int64.toInt_add, toInt_i64, Int32.toInt_toInt64, bmod64] <;> omega

/-- lane_unzz of a Wrap lane on whole numbers, for the z a k-bit read can give. -/
theorem laneUnzz_wrap {base z : UInt32} {S : UInt64} (h : S.toNat ≤ 2^32)
    (hb : base.toNat < S.toNat) (hz : z.toNat < S.toNat) :
    ∃ v, laneUnzz base z S .wrap = some v ∧ (v.toNat : Int) = ((base.toNat : Int) + (unzigzag z).toInt) % S.toNat := by
  refine ⟨_, rfl, ?_⟩
  have hS : S.toInt64.toInt = S.toNat := toInt_toInt64 (by omega)
  have ht := toInt_base_add (b := base) (z := z)
  have hu := toInt_unzigzag z
  generalize i64 base + (unzigzag z).toInt64 = t at ht ⊢
  have z0 : (0 : Int64).toInt = 0 := by decide
  have h1 : (t + (if t < 0 then S.toInt64 else 0)).toInt = if t.toInt < 0 then t.toInt + S.toNat else t.toInt := by
    simp only [Int64.lt_iff_toInt_lt, z0]
    split <;> rw [Int64.toInt_add] <;> simp only [hS, z0] <;> rw [bmod64] <;> split at hu <;> omega
  generalize t + (if t < 0 then S.toInt64 else 0) = t1 at h1 ⊢
  have h2 : (t1 - (if t1 ≥ S.toInt64 then S.toInt64 else 0)).toInt = if t1.toInt ≥ S.toNat then t1.toInt - S.toNat else t1.toInt := by
    simp only [ge_iff_le, Int64.le_iff_toInt_le, hS]
    split <;> rw [Int64.toInt_sub] <;> simp only [hS, z0] <;> rw [bmod64] <;> split at hu <;> split at h1 <;> omega
  rw [toNat_u32, h2, ← ht]
  have r : 0 ≤ (if t1.toInt ≥ S.toNat then t1.toInt - S.toNat else t1.toInt) ∧
      (if t1.toInt ≥ S.toNat then t1.toInt - S.toNat else t1.toInt) < S.toNat := by
    split at hu <;> split at h1 <;> split <;> omega
  rw [Int.emod_eq_of_lt (by omega) (by omega), ← Int.emod_eq_of_lt r.1 r.2]
  split
  · rw [Int.sub_emod_right, h1]; split <;> simp
  · rw [h1]; split <;> simp

/-- lane_unzz of a Delta lane on whole numbers, for any z at all. -/
theorem laneUnzz_delta (base z : UInt32) {S : UInt64} (h : S.toNat ≤ 2^32) :
    let t := (base.toNat : Int) + (unzigzag z).toInt
    if 0 ≤ t ∧ t < S.toNat then ∃ v, laneUnzz base z S .delta = some v ∧ (v.toNat : Int) = t
    else laneUnzz base z S .delta = none := by
  intro t
  have ht := toInt_base_add (b := base) (z := z)
  have hS : S.toInt64.toInt = S.toNat := toInt_toInt64 (by omega)
  have z0 : (0 : Int64).toInt = 0 := by decide
  simp only [laneUnzz, ge_iff_le, Bool.or_eq_true, decide_eq_true_eq, Int64.lt_iff_toInt_lt, Int64.le_iff_toInt_le, hS, z0, ht]
  split
  · rw [ite_eq_right (by omega)]
    refine ⟨_, rfl, ?_⟩
    rw [toNat_u32, ht]; omega
  · rw [ite_eq_left (by omega)]

/-- Decode undoes encode, for every STEPS the generator can make and beyond. -/
theorem lane_roundtrip {cur base : UInt32} {S : UInt64} {c : Code} (h : S.toNat ≤ maxSteps c)
    (hc : cur.toNat < S.toNat) (hb : base.toNat < S.toNat) :
    laneUnzz base (laneZz cur base S c) S c = some cur := by
  have hz := toNat_laneZz h hc hb
  have hu := toInt_unzigzag (laneZz cur base S c)
  dsimp only at hz
  cases c
  · simp only [maxSteps] at h
    have n : nearI ((cur.toNat : Int) - base.toNat) S.toNat .delta = (cur.toNat : Int) - base.toNat := rfl
    have hd := laneUnzz_delta base (laneZz cur base S .delta) (S := S) (by omega)
    have e : (base.toNat : Int) + (unzigzag (laneZz cur base S .delta)).toInt = cur.toNat := by
      split at hz <;> split at hu <;> omega
    simp only [e] at hd
    rw [ite_eq_left (by omega)] at hd
    obtain ⟨v, hv, hn⟩ := hd
    rw [hv]; congr 1; exact UInt32.toNat_inj.mp (by omega)
  · simp only [maxSteps] at h
    have n := nearI_wrap (d := (cur.toNat : Int) - base.toNat) (S := S.toNat) (by omega) (by omega)
    obtain ⟨v, hv, hn⟩ := laneUnzz_wrap (z := laneZz cur base S .wrap) h hb (by split at hz <;> omega)
    rw [hv]; congr 1; apply UInt32.toNat_inj.mp
    have e : (unzigzag (laneZz cur base S .wrap)).toInt = nearI ((cur.toNat : Int) - base.toNat) S.toNat .wrap := by
      split at hz <;> split at hu <;> omega
    rw [e] at hn
    have : ((base.toNat : Int) + nearI ((cur.toNat : Int) - base.toNat) S.toNat .wrap) % S.toNat = cur.toNat := by
      rcases n.2.2 with q | q | q <;> rw [q]
      · rw [Int.emod_eq_of_lt] <;> omega
      · rw [show (base.toNat : Int) + ((cur.toNat : Int) - base.toNat - S.toNat) = cur.toNat - S.toNat by omega,
          Int.sub_emod_right, Int.emod_eq_of_lt] <;> omega
      · rw [show (base.toNat : Int) + ((cur.toNat : Int) - base.toNat + S.toNat) = cur.toNat + S.toNat by omega,
          Int.add_emod_right, Int.emod_eq_of_lt] <;> omega
    omega

/-- The bound on Delta is exact: one step more and the largest value against 0 is refused. -/
theorem delta_roundtrip_fails {S : UInt64} (h : 2^31 < S.toNat) (h' : S.toNat ≤ 2^32) :
    laneUnzz 0 (laneZz (S - 1).toUInt32 0 S .delta) S .delta = none := by
  have hn : ((S - 1).toUInt32).toNat = S.toNat - 1 := by
    rw [UInt64.toNat_toUInt32, toNat_pred (by omega)]; omega
  have hz : (unzigzag (laneZz (S - 1).toUInt32 0 S .delta)).toInt = (S.toNat : Int) - 1 - 2^32 := by
    rw [laneZz, unzigzag_zigzag, Int64.toInt_toInt32, near64, toInt_diff, hn, Int.bmod_def]
    simp only [show (0 : UInt32).toNat = 0 from rfl]; split <;> omega
  have hd := laneUnzz_delta 0 (laneZz (S - 1).toUInt32 0 S .delta) (S := S) h'
  simp only [hz, show (0 : UInt32).toNat = 0 from rfl] at hd
  rw [ite_eq_right (by omega)] at hd
  exact hd

/-- A hostile z can not take a Wrap value out of range, while it is under STEPS. -/
theorem laneUnzz_in_range {base z v : UInt32} {S : UInt64} {c : Code} (h : S.toNat ≤ 2^32)
    (hb : base.toNat < S.toNat) (hz : c = .wrap → z.toNat < S.toNat)
    (hv : laneUnzz base z S c = some v) : v.toNat < S.toNat := by
  cases c
  · have hd := laneUnzz_delta base z h
    simp only at hd
    split at hd
    · obtain ⟨w, hw, hn⟩ := hd
      rw [hv] at hw; injection hw with hw; subst hw; omega
    · rw [hv] at hd; cases hd
  · obtain ⟨w, hw, hn⟩ := laneUnzz_wrap h hb (hz rfl)
    rw [hv] at hw; injection hw with hw; subst hw
    have := Int.emod_lt_of_pos ((base.toNat : Int) + (unzigzag z).toInt) (show (0 : Int) < S.toNat by omega)
    omega

/-- lane_pred's value on whole numbers: what the comment above it promises. -/
def predI (b v ratio S : Int) (c : Code) : Int :=
  let p := b + (nearI (b - v) S c * ratio + 32768) / 65536
  match c with
  | .delta => max 0 (min p (S - 1))
  | .wrap => p % S

theorem nearI_abs {d S : Int} (c : Code) (l : -S < d) (g : d < S) :
    -(S - 1) ≤ nearI d S c ∧ nearI d S c ≤ S - 1 := by
  cases c
  · simp only [nearI]; omega
  · have := nearI_wrap l g; omega

theorem mul_bounds {d r D R : Int} (l : -D ≤ d) (g : d ≤ D) (r0 : 0 ≤ r) (rR : r ≤ R) :
    -(D * R) ≤ d * r ∧ d * r ≤ D * R := by
  have a := Int.mul_le_mul_of_nonneg_right g r0
  have b := Int.mul_le_mul_of_nonneg_right l r0
  have c := Int.mul_le_mul_of_nonneg_left rR (show 0 ≤ D by omega)
  rw [Int.neg_mul] at b
  omega

theorem toInt_sar16 (x : Int64) : (x >>> 16).toInt = x.toInt / 65536 := by
  have e : (x >>> 16).toBitVec = x.toBitVec.sshiftRight 16 := by
    simp [Int64.toBitVec_shiftRight]
  rw [← Int64.toInt_toBitVec, e, BitVec.toInt_sshiftRight, Int64.toInt_toBitVec, Int.shiftRight_eq_div_pow]
  rfl

theorem pow_of_and {n : Nat} (h0 : 1 ≤ n) (h : n &&& (n - 1) = 0) : ∃ k, n = 2 ^ k := by
  exact (Nat.and_sub_one_eq_zero_iff_isPowerOfTwo (by omega)).mp h

/-- Masking with STEPS - 1 is the floored remainder when STEPS is a power of 2, for a negative x too. -/
theorem mask_emod {w : Nat} (x : BitVec w) (k : Nat) (hk : k ≤ w) :
    ((x.toNat &&& (2 ^ k - 1) : Nat) : Int) = x.toInt % (2 ^ k : Nat) := by
  rw [Nat.and_two_pow_sub_one_eq_mod, BitVec.toInt_eq_toNat_bmod, Int.natCast_emod]
  obtain ⟨q, hq⟩ := Nat.pow_dvd_pow 2 hk
  rw [Int.emod_emod_of_dvd (↑x.toNat) (Int.natCast_dvd_natCast.mpr ⟨q, hq⟩) |>.symm]
  rw [Int.bmod_def]
  split
  · rfl
  · rw [hq, Int.natCast_mul, Int.sub_mul_emod_self_left]

theorem pow2_of_and {S : UInt64} (h1 : 1 ≤ S.toNat) (h2 : S.toNat ≤ 2^32) (h : S &&& (S - 1) = 0) :
    ∃ k, k ≤ 32 ∧ S.toNat = 2 ^ k := by
  have e := congrArg UInt64.toNat h
  rw [UInt64.toNat_and, toNat_pred h1] at e
  obtain ⟨k, hk⟩ := pow_of_and h1 e
  exact ⟨k, (Nat.pow_le_pow_iff_right (by decide)).mp (hk ▸ h2), hk⟩

theorem toInt_fmod64 {a b : Int64} (h : 0 < b.toInt) : (fmod64 a b).toInt = a.toInt % b.toInt := by
  have l := Int64.toInt_lt b
  have m1 := Int.tmod_lt_of_pos a.toInt h
  have q := Int.emod_nonneg a.toInt (show b.toInt ≠ 0 by omega)
  have z0 : (0 : Int64).toInt = 0 := by decide
  have t := Int.tmod_eq_emod (a := a.toInt) (b := b.toInt)
  have u := Int.emod_lt_of_pos a.toInt h
  simp only [fmod64, Int64.lt_iff_toInt_lt, z0, Int64.toInt_mod]
  split
  · rw [Int64.toInt_add, Int64.toInt_mod, bmod64] <;> split at t <;> omega
  · rw [Int64.toInt_mod]; split at t <;> omega

theorem toInt_fmod32 {a b : Int32} (h : 0 < b.toInt) : (fmod32 a b).toInt = a.toInt % b.toInt := by
  have l := Int32.toInt_lt b
  have m1 := Int.tmod_lt_of_pos a.toInt h
  have q := Int.emod_nonneg a.toInt (show b.toInt ≠ 0 by omega)
  have z0 : (0 : Int32).toInt = 0 := by decide
  have t := Int.tmod_eq_emod (a := a.toInt) (b := b.toInt)
  have u := Int.emod_lt_of_pos a.toInt h
  simp only [fmod32, Int32.lt_iff_toInt_lt, z0, Int32.toInt_mod]
  split
  · rw [Int32.toInt_add, Int32.toInt_mod, bmod32] <;> split at t <;> omega
  · rw [Int32.toInt_mod]; split at t <;> omega

theorem toNat_steps32 {S : UInt64} (h : S.toNat < 2^32) : S.toUInt32.toNat = S.toNat := by
  rw [UInt64.toNat_toUInt32]; omega

theorem and_steps {S : UInt64} : (S &&& (S - 1) = 0) ∨ ¬(S &&& (S - 1) = 0) := Decidable.em _

/-- lane_pred is the rounded, clamped or wrapped value its comment names, for every STEPS up to 2^32. -/
theorem lanePred_spec {base prev : UInt32} {ratio : Int64} {S : UInt64} {c : Code}
    (hS : S.toNat ≤ 2^32) (hb : base.toNat < S.toNat) (hv : prev.toNat < S.toNat)
    (r0 : 0 ≤ ratio.toInt) (r1 : ratio.toInt ≤ 63 * 65536) :
    ((lanePred base prev ratio S c).toNat : Int) = predI base.toNat prev.toNat ratio.toInt S.toNat c := by
  have hd : (near64 (i64 base - i64 prev) S c).toInt = nearI ((base.toNat : Int) - prev.toNat) S.toNat c := by
    rw [toInt_near64 (by omega) (by omega) (by rw [toInt_diff]; omega) (by rw [toInt_diff]; omega), toInt_diff]
  have ab := nearI_abs c (d := (base.toNat : Int) - prev.toNat) (S := S.toNat) (by omega) (by omega)
  have mb := mul_bounds (D := (S.toNat : Int) - 1) ab.1 ab.2 r0 r1
  have hI : S.toInt64.toInt = S.toNat := toInt_toInt64 (by omega)
  have hp : (i64 base + ((near64 (i64 base - i64 prev) S c * ratio + 0x8000) >>> 16)).toInt =
      (base.toNat : Int) + (nearI ((base.toNat : Int) - prev.toNat) S.toNat c * ratio.toInt + 32768) / 65536 := by
    rw [Int64.toInt_add, toInt_sar16, Int64.toInt_add, Int64.toInt_mul, hd, toInt_i64,
      show (0x8000 : Int64).toInt = 32768 from by decide]
    generalize nearI ((base.toNat : Int) - prev.toNat) S.toNat c * ratio.toInt = x at mb ⊢
    rw [bmod64 (x := x), bmod64 (x := x + 32768), bmod64] <;> omega
  have z0 : (0 : Int64).toInt = 0 := by decide
  simp only [lanePred, predI, ← hp]
  have pb : -2^55 < (i64 base + ((near64 (i64 base - i64 prev) S c * ratio + 0x8000) >>> 16)).toInt ∧
      (S.toNat ≤ 2^25 → -2^31 ≤ (i64 base + ((near64 (i64 base - i64 prev) S c * ratio + 0x8000) >>> 16)).toInt ∧
        (i64 base + ((near64 (i64 base - i64 prev) S c * ratio + 0x8000) >>> 16)).toInt < 2^31) := by
    rw [hp]; generalize nearI ((base.toNat : Int) - prev.toNat) S.toNat c * ratio.toInt = x at mb ⊢; omega
  generalize i64 base + ((near64 (i64 base - i64 prev) S c * ratio + 0x8000) >>> 16) = p at pb ⊢
  cases c
  · have h1 : (S.toInt64 - 1).toInt = (S.toNat : Int) - 1 := by
      rw [Int64.toInt_sub, hI, show (1 : Int64).toInt = 1 from by decide, bmod64] <;> omega
    simp only [gt_iff_lt, Int64.lt_iff_toInt_lt, h1, z0]
    rw [toNat_u32]
    split
    · rw [z0]; omega
    · split
      · rw [h1]; omega
      · omega
  · simp only [ge_iff_le, Int64.lt_iff_toInt_lt, Int64.le_iff_toInt_le, hI, z0, Bool.and_eq_true, decide_eq_true_eq]
    have pos : (0 : Int) < S.toNat := by omega
    have m0 := Int.emod_nonneg p.toInt (show (S.toNat : Int) ≠ 0 by omega)
    have m1 := Int.emod_lt_of_pos p.toInt pos
    split
    · rw [toNat_u32, Int.emod_eq_of_lt (b := S.toNat)] <;> omega
    · split
      · rename_i h
        obtain ⟨k, hk, e⟩ := pow2_of_and (by omega) hS h
        have m := mask_emod p.toBitVec k (by omega)
        rw [Int64.toInt_toBitVec, ← e] at m
        have n : (u32 (p &&& (S - 1).toInt64)).toNat = (p.toBitVec.toNat &&& (S.toNat - 1)) % 2^32 := by
          have t : (u32 (p &&& (S - 1).toInt64)).toNat = (p.toBitVec.toNat &&& (S - 1).toNat) % 2^32 := by
            rw [u32, UInt64.toNat_toUInt32]; rfl
          rw [t, toNat_pred (by omega)]
        omega
      · split
        · rename_i h
          have h : S.toNat ≤ 2^25 := UInt64.le_iff_toNat_le.mp h
          have q : S.toUInt32.toInt32.toInt = S.toNat := by
            rw [toInt_toInt32] <;> rw [toNat_steps32 (by omega)]; omega
          have pq := pb.2 h
          rw [toNat_toUInt32, toInt_fmod32 (by omega), q, Int64.toInt_toInt32, bmod32 pq.1 pq.2]
          omega
        · rw [toNat_u32, toInt_fmod64 (by omega), hI]; omega

theorem toInt_steps32 {S : UInt64} (h : S.toNat < 2^31) : S.toUInt32.toInt32.toInt = S.toNat := by
  rw [toInt_toInt32] <;> rw [toNat_steps32 (by omega)]; omega

theorem toInt_laneNear {d : Int32} {S : UInt64} {c : Code} (h1 : 1 ≤ S.toNat) (h2 : S.toNat ≤ 2^30)
    (l : -(S.toNat : Int) < d.toInt) (g : d.toInt < S.toNat) :
    (laneNear d S c).toInt = nearI d.toInt S.toNat c := by
  cases c
  · rfl
  · have hS := toInt_steps32 (S := S) (by omega)
    have hp : ((S - 1).toUInt32.toInt32 / 2).toInt = ((S.toNat : Int) - 1) / 2 := by
      rw [Int32.toInt_div, toInt_steps32 (by rw [toNat_pred h1]; omega), toNat_pred h1,
        show (2 : Int32).toInt = 2 from by decide, Int.tdiv_eq_ediv_of_nonneg (by omega), bmod32] <;> omega
    have hh : (-(S / 2).toUInt32.toInt32).toInt = -((S.toNat : Int) / 2) := by
      rw [Int32.toInt_neg, toInt_steps32 (by rw [toNat_half]; omega), toNat_half, bmod32] <;> omega
    have hd : (if d > (S - 1).toUInt32.toInt32 / 2 then d - S.toUInt32.toInt32 else d).toInt =
        if d.toInt > ((S.toNat : Int) - 1) / 2 then d.toInt - S.toNat else d.toInt := by
      simp only [gt_iff_lt, Int32.lt_iff_toInt_lt, hp]
      split
      · rw [Int32.toInt_sub, hS, bmod32] <;> omega
      · rfl
    simp only [laneNear, nearI]
    rw [← hd]
    generalize (if d > (S - 1).toUInt32.toInt32 / 2 then d - S.toUInt32.toInt32 else d) = e at hd
    simp only [Int32.lt_iff_toInt_lt, hh]
    split
    · rw [Int32.toInt_add, hS, bmod32] <;> split at hd <;> omega
    · rfl

theorem toInt_diff32 {a b : UInt32} (ha : a.toNat < 2^31) (hb : b.toNat < 2^31) :
    (a.toInt32 - b.toInt32).toInt = (a.toNat : Int) - b.toNat := by
  rw [Int32.toInt_sub, toInt_toInt32 ha, toInt_toInt32 hb, bmod32] <;> omega

/-- The 32-bit zigzag sweep writes lane_zz's code. The code uses it for STEPS up to 2^25; it holds to 2^30. -/
theorem sweepZz_eq {cur base : UInt32} {S : UInt64} {c : Code} (hS : S.toNat ≤ 2^30)
    (hc : cur.toNat < S.toNat) (hb : base.toNat < S.toNat) :
    sweepZz cur base S c = laneZz cur base S c := by
  apply UInt32.toNat_inj.mp
  have hz := toNat_laneZz (c := c) (by cases c <;> simp only [maxSteps] <;> omega) hc hb
  dsimp only at hz
  have h := toNat_zigzag (laneNear (cur.toInt32 - base.toInt32) S c)
  have e := toInt_diff32 (a := cur) (b := base) (by omega) (by omega)
  rw [toInt_laneNear (by omega) hS (by omega) (by omega), e] at h
  rw [sweepZz]; omega

/-- No step of the 32-bit extrapolation leaves an i32, so its wrapping never acts. -/
theorem sweep_no_overflow {b v pace S : Int} {c : Code} (hS : S ≤ 2^25) (b0 : 0 ≤ b) (hb : b < S)
    (v0 : 0 ≤ v) (hv : v < S) (p0 : 0 ≤ pace) (p1 : pace ≤ 63) :
    (-2^31 ≤ nearI (b - v) S c * pace ∧ nearI (b - v) S c * pace < 2^31) ∧
    (-2^31 ≤ b + nearI (b - v) S c * pace ∧ b + nearI (b - v) S c * pace < 2^31) := by
  have ab := nearI_abs c (d := b - v) (S := S) (by omega) (by omega)
  have mb := mul_bounds (D := S - 1) ab.1 ab.2 p0 p1
  omega

theorem sweepPred_spec {base prev : UInt32} {pace : Int32} {S : UInt64} {c : Code}
    (hS : S.toNat ≤ 2^25) (hb : base.toNat < S.toNat) (hv : prev.toNat < S.toNat)
    (p0 : 0 ≤ pace.toInt) (p1 : pace.toInt ≤ 63) :
    ((sweepPred base prev pace S c).toNat : Int) = predI base.toNat prev.toNat (pace.toInt * 65536) S.toNat c := by
  have nb := sweep_no_overflow (c := c) (b := base.toNat) (v := prev.toNat) (S := S.toNat)
    (by omega) (by omega) (by omega) (by omega) (by omega) p0 p1
  have hI := toInt_steps32 (S := S) (by omega)
  have hp : (base.toInt32 + laneNear (base.toInt32 - prev.toInt32) S c * pace).toInt =
      (base.toNat : Int) + nearI ((base.toNat : Int) - prev.toNat) S.toNat c * pace.toInt := by
    have e := toInt_diff32 (a := base) (b := prev) (by omega) (by omega)
    rw [Int32.toInt_add, Int32.toInt_mul, toInt_laneNear (by omega) (by omega) (by omega) (by omega), e,
      toInt_toInt32 (by omega), bmod32 nb.1.1 nb.1.2, bmod32 nb.2.1 nb.2.2]
  have r : (nearI ((base.toNat : Int) - prev.toNat) S.toNat c * (pace.toInt * 65536) + 32768) / 65536 =
      nearI ((base.toNat : Int) - prev.toNat) S.toNat c * pace.toInt := by
    rw [← Int.mul_assoc]; omega
  have z0 : (0 : Int32).toInt = 0 := by decide
  simp only [sweepPred, predI, r, ← hp]
  rw [← hp] at nb
  generalize base.toInt32 + laneNear (base.toInt32 - prev.toInt32) S c * pace = p at nb ⊢
  have h1 : (S.toUInt32.toInt32 - 1).toInt = (S.toNat : Int) - 1 := by
    rw [Int32.toInt_sub, hI, show (1 : Int32).toInt = 1 from by decide, bmod32] <;> omega
  cases c
  · simp only [gt_iff_lt, Int32.lt_iff_toInt_lt, h1, z0]
    rw [toNat_toUInt32]
    split
    · rw [z0]; omega
    · split
      · rw [h1]; omega
      · omega
  · have pos : (0 : Int) < S.toNat := by omega
    have m0 := Int.emod_nonneg p.toInt (show (S.toNat : Int) ≠ 0 by omega)
    have m1 := Int.emod_lt_of_pos p.toInt pos
    dsimp only
    split
    · rename_i h
      obtain ⟨k, hk, e⟩ := pow2_of_and (by omega) (by omega) h
      have m := mask_emod p.toBitVec k hk
      rw [Int32.toInt_toBitVec, ← e] at m
      have t : (p &&& (S.toUInt32.toInt32 - 1)).toUInt32.toNat =
          p.toBitVec.toNat &&& (S.toUInt32.toInt32 - 1).toUInt32.toNat := by rfl
      have n := toNat_toUInt32 (S.toUInt32.toInt32 - 1)
      rw [h1] at n
      rw [t, show (S.toUInt32.toInt32 - 1).toUInt32.toNat = S.toNat - 1 by omega]
      exact m
    · rw [toNat_toUInt32, toInt_fmod32 (by omega), hI]; omega

/-- What lane_put and lane_get rest on when one end sweeps and the other goes id by id. -/
theorem sweepPred_eq {base prev : UInt32} {pace : Int32} {ratio : Int64} {S : UInt64} {c : Code}
    (hS : S.toNat ≤ 2^25) (hb : base.toNat < S.toNat) (hv : prev.toNat < S.toNat)
    (p0 : 0 ≤ pace.toInt) (p1 : pace.toInt ≤ 63) (hr : ratio.toInt = pace.toInt * 65536) :
    sweepPred base prev pace S c = lanePred base prev ratio S c := by
  apply UInt32.toNat_inj.mp
  have a := sweepPred_spec (c := c) hS hb hv p0 p1
  have b := lanePred_spec (ratio := ratio) (c := c) (by omega) hb hv (by omega) (by omega)
  rw [hr] at b; omega

/-- SWEEP_STEPS is exact for Delta: at 2^25 + 1 steps the sweep overflows and gives 0 for 2^25. -/
theorem sweepPred_fails_past :
    sweepPred 33554432 0 63 33554433 .delta = 0 ∧ lanePred 33554432 0 (63 * 65536) 33554433 .delta = 33554432 := by
  decide

/-- The ratio of any packet client_apply lets through (back <= 63) is one lanePred_spec covers. -/
theorem laneRatio_bound {offset gap : UInt32} (h : offset.toNat ≤ 63) (g : gap.toNat < 2^16) :
    0 ≤ (laneRatio offset gap).toInt ∧ (laneRatio offset gap).toInt ≤ 63 * 65536 := by
  unfold laneRatio
  split
  · rename_i h0
    have g0 : gap.toNat ≠ 0 := fun e => h0 (UInt32.toNat_inj.mp e)
    have e : ((offset <<< 16 + gap / 2) / gap).toNat = (offset.toNat * 65536 + gap.toNat / 2) / gap.toNat := by
      have a : (offset <<< 16).toNat = offset.toNat * 65536 := by
        rw [UInt32.toNat_shiftLeft, Nat.shiftLeft_eq, show (16 : UInt32).toNat % 32 = 16 from rfl]; omega
      have b : (gap / 2).toNat = gap.toNat / 2 := by rw [UInt32.toNat_div]; rfl
      rw [UInt32.toNat_div, UInt32.toNat_add, a, b, Nat.mod_eq_of_lt (by omega)]
    have u : (offset.toNat * 65536 + gap.toNat / 2) / gap.toNat ≤ 63 * 65536 :=
      Nat.div_le_of_le_mul (by omega)
    rw [toInt_i64, e]; omega
  · exact ⟨by decide, by decide⟩

end Lane

#print axioms Lane.lane_roundtrip
#print axioms Lane.delta_roundtrip_fails
#print axioms Lane.laneUnzz_in_range
#print axioms Lane.lanePred_spec
#print axioms Lane.sweepZz_eq
#print axioms Lane.sweepPred_eq
#print axioms Lane.sweepPred_fails_past
#print axioms Lane.laneRatio_bound
