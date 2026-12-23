/-
The score of wire/watch (proc `trial` in watch.odin) and an honest player who meets it. The Odin score is the
logarithm of the one here: it adds log a on a hit and log b on a miss, never goes below 0, flags at
log H, and goes on from log K, where K * K = H.
-/
namespace Flag

/-- One signal's numbers: a hit multiplies the score by `a`, a miss by `b`. -/
structure Signal where
  honest : Rat
  a : Rat
  b : Rat
  H : Rat
  K : Rat

/-- The score after a trial that multiplies it by `x`, and how many flags the trial raised. -/
def after (s : Signal) (score x : Rat) : Rat × Rat :=
  if score * x ≤ 1 then (1, 0)
  else if s.H ≤ score * x then (s.K, 1)
  else (score * x, 0)

/-- The flags to expect from `n` more trials. `p past` is the chance that the next trial hits after the
trials `past` (true: a hit; the newest first). -/
def flags (s : Signal) (p : List Bool → Rat) : Nat → List Bool → Rat → Rat
  | 0, _, _ => 0
  | n + 1, past, score =>
    let hit := after s score s.a
    let miss := after s score s.b
    p past * (hit.2 + flags s p n (true :: past) hit.1)
      + (1 - p past) * (miss.2 + flags s p n (false :: past) miss.1)

end Flag
