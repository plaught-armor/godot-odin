import FlagModel
namespace Flag

theorem after_ge (s : Signal) (score x : Rat) (hK : 1 ≤ s.K) : 1 ≤ (after s score x).1 := by
  unfold after
  split
  · grind
  · split <;> grind

/-- A trial never leaves more than it was worth, but for the score's floor of 1. -/
theorem after_le (s : Signal) (score x : Rat) :
    (after s score x).2 * (s.H - s.K) + (after s score x).1 ≤ (if score * x ≤ 1 then 1 else score * x) := by
  unfold after
  split
  · grind
  · split <;> grind

/-- An honest player's trial raises the score by at most cheat - honest on average: that much at the
floor, less above it. -/
theorem trial_le (s : Signal) (p cheat score : Rat) (p1 : p ≤ s.honest) (hh : s.honest ≤ cheat) (hc : cheat ≤ 1)
    (h1 : 1 ≤ score) (ha : 1 ≤ s.a) (hb1 : s.b ≤ 1) (hac : s.honest * s.a = cheat) (hbc : (1 - s.honest) * s.b = 1 - cheat) :
    p * (score * s.a) + (1 - p) * (if score * s.b ≤ 1 then 1 else score * s.b) ≤ score + (cheat - s.honest) := by
  split
  · have := Rat.mul_nonneg (show 0 ≤ s.honest - p by grind)
      (show 0 ≤ score * s.a - 1 by
        have := Rat.mul_nonneg (show 0 ≤ score - 1 by grind) (show 0 ≤ s.a by grind)
        grind)
    have := Rat.mul_nonneg (show 0 ≤ score - 1 by grind) (show 0 ≤ 1 - cheat by grind)
    have : score * (s.honest * s.a) = score * cheat := by rw [hac]
    grind
  · have := Rat.mul_nonneg (show 0 ≤ s.honest - p by grind) (show 0 ≤ s.a - s.b by grind)
    have := Rat.mul_nonneg (show 0 ≤ score by grind) (show 0 ≤ 1 - (p * s.a + (1 - p) * s.b) by grind)
    grind

theorem flags_le (s : Signal) (cheat : Rat) (p : List Bool → Rat) (hp : ∀ past, 0 ≤ p past ∧ p past ≤ s.honest)
    (hh : s.honest ≤ cheat) (hc : cheat ≤ 1) (hK : 1 ≤ s.K) (ha : 1 ≤ s.a) (hb1 : s.b ≤ 1)
    (hac : s.honest * s.a = cheat) (hbc : (1 - s.honest) * s.b = 1 - cheat) (n : Nat) :
    ∀ past score, 1 ≤ score → flags s p n past score * (s.H - s.K) ≤ n * (cheat - s.honest) + score - 1 := by
  induction n with
  | zero => intro past score h; simp only [flags]; grind
  | succ n ih =>
    intro past score h
    have ⟨p0, p1⟩ := hp past
    have hit := after_le s score s.a
    have miss := after_le s score s.b
    have big : 1 ≤ score * s.a := by
      have := Rat.mul_nonneg (show 0 ≤ score - 1 by grind) (show 0 ≤ s.a by grind)
      grind
    have ihit := ih (true :: past) _ (after_ge s score s.a hK)
    have imiss := ih (false :: past) _ (after_ge s score s.b hK)
    have t := trial_le s (p past) cheat score p1 hh hc h ha hb1 hac hbc
    have u := Rat.mul_le_mul_of_nonneg_left (c := p past)
      (show ((after s score s.a).2 + flags s p n (true :: past) (after s score s.a).1) * (s.H - s.K)
        ≤ n * (cheat - s.honest) + score * s.a - 1 by grind) p0
    have v := Rat.mul_le_mul_of_nonneg_left (c := 1 - p past)
      (show ((after s score s.b).2 + flags s p n (false :: past) (after s score s.b).1) * (s.H - s.K)
        ≤ n * (cheat - s.honest) + (if score * s.b ≤ 1 then 1 else score * s.b) - 1 by grind) (by grind)
    simp only [flags]
    have c : ((n + 1 : Nat) : Rat) = n + 1 := by simp
    rw [c]
    grind

theorem flags_nonneg (s : Signal) (p : List Bool → Rat) (hp : ∀ past, 0 ≤ p past ∧ p past ≤ 1) (n : Nat) :
    ∀ past score, 0 ≤ flags s p n past score := by
  have one (score x : Rat) : 0 ≤ (after s score x).2 := by
    unfold after
    split
    · grind
    · split <;> grind
  induction n with
  | zero => intro past score; simp only [flags]; grind
  | succ n ih =>
    intro past score
    have ⟨p0, p1⟩ := hp past
    have := Rat.mul_nonneg p0 (Rat.add_nonneg (one score s.a) (ih (true :: past) (after s score s.a).1))
    have := Rat.mul_nonneg (show 0 ≤ 1 - p past by grind) (Rat.add_nonneg (one score s.b) (ih (false :: past) (after s score s.b).1))
    simp only [flags]
    grind

theorem le_div {x z d : Rat} (hd : 0 < d) (h : x * d ≤ z) : x ≤ z / d := by
  have e : z / d * d = z := by grind
  exact Rat.le_of_mul_le_mul_right (by rw [e]; exact h) hd

/-- What `watch.init` makes of an `Odds` and a limit of 2 log K. -/
def ofOdds (honest cheat K : Rat) : Signal :=
  { honest, a := cheat / honest, b := (1 - cheat) / (1 - honest), H := K * K, K }

/-- The promise of `Config.flag_hours`. Say a player hits with a chance that may move with everything that
came before, but never passes `honest`, and makes at most `hourly` trials an hour. Then `played` hours raise
at most played / (flag_hours * signals) flags of one signal on average, so played / flag_hours over all of
them, the repeats at half the evidence included. `hk` is how `watch.init` sets the limit. -/
theorem honest_flags (honest cheat hourly flag_hours signals K played : Rat) (p : List Bool → Rat) (n : Nat)
    (hh : 0 < honest) (hc : honest < cheat) (h1 : cheat < 1) (hy : 0 < hourly) (hf : 0 < flag_hours) (hs : 0 < signals)
    (hK : 1 ≤ K) (hk : hourly * flag_hours * signals * (cheat - honest) ≤ K * K - K)
    (hp : ∀ past, 0 ≤ p past ∧ p past ≤ honest) (hn : n ≤ hourly * played) :
    flags (ofOdds honest cheat K) p n [] 1 ≤ played / (flag_hours * signals) := by
  have hac : honest * (cheat / honest) = cheat := by grind
  have hbc : (1 - honest) * ((1 - cheat) / (1 - honest)) = 1 - cheat := by grind
  have ha : 1 ≤ cheat / honest := le_div hh (by grind)
  have hb1 : (1 - cheat) / (1 - honest) ≤ 1 := by
    exact Rat.le_of_mul_le_mul_left (c := 1 - honest) (by rw [hbc]; grind) (by grind)
  have main := flags_le (ofOdds honest cheat K) cheat p hp (by simp only [ofOdds]; grind) (by grind) hK ha hb1 hac hbc n [] 1 (by grind)
  have pos := flags_nonneg (ofOdds honest cheat K) p (fun past => ⟨(hp past).1, by have := (hp past).2; grind⟩) n [] 1
  generalize flags (ofOdds honest cheat K) p n [] 1 = F at main pos ⊢
  simp only [ofOdds] at main
  apply le_div (Rat.mul_pos hf hs)
  have hd : 0 < hourly * (cheat - honest) := Rat.mul_pos hy (by grind)
  apply Rat.le_of_mul_le_mul_right _ hd
  have := Rat.mul_le_mul_of_nonneg_left hk pos
  have := Rat.mul_le_mul_of_nonneg_right hn (show 0 ≤ cheat - honest by grind)
  grind

end Flag
