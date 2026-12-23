# Proofs

Lean 4 proofs about small pieces of Odin arithmetic. Nothing here ships or is needed to build.

`tools/proofs.sh` takes about 10 seconds. It checks the proofs, then runs `check.sh`, which gives the
models 180,000 inputs and compares the Odin procs with the results. The proofs are about the models,
which are written by hand; that second step is a test, not a proof, that the code does the same.

`example/build.sh` runs it after the wire tests. Without Lean the script says so and exits 77, and
the build goes on. CI has no Lean, so it skips the step.

## Rules

1. Read the theorem's statement first. Lean checks that the proof fits the statement, not that the
   statement says what you need. State it so that a person can check it without reading the proof.
2. No `sorry`, `axiom`, `native_decide` or `unsafe`. The script looks at every theorem in the
   directory and refuses one that rests on more than Lean's three standard axioms.
3. `bv_decide` trusts Lean's compiler, so it is refused too, unless `compiler_trust.txt` in the
   directory names the theorem, one to a line. A theorem that uses it is named as well. Take this for
   bit mixing that has no short proof, and prefer a proof without it.
4. Every proof is paired with a test that runs the real Odin proc against the model. The script
   refuses a directory without a `check.sh`.
5. If a loop over all inputs is feasible, write that test instead of a proof.

## Setup

The version is 4.37.1, set in `tools/proofs.sh`. Unpack its release from
<https://github.com/leanprover/lean4/releases> (3.3 GB unpacked) and set `LEAN` to its `bin/lean`,
have `lean` on `PATH`, or link the unpacked directory as `tmp/lean/tc` in the main checkout.

## What is proved

The scalar lane arithmetic of `wire/codec/codec.odin`, in `LaneProofs.lean`:

| Theorem | Says |
|---|---|
| `lane_roundtrip` | `lane_unzz` undoes `lane_zz`: Delta up to 2^31 steps, Wrap up to 2^32. |
| `delta_roundtrip_fails` | The Delta bound is exact: every step count above it loses a value. |
| `laneUnzz_in_range` | A hostile code never decodes to a value out of range. |
| `lanePred_spec` | `lane_pred` is the exact rounded value, clamped or wrapped, up to 2^32 steps. |
| `laneRatio_bound` | The ratio of every accepted packet is one `lanePred_spec` covers. |
| `sweepZz_eq`, `sweepPred_eq` | The 32-bit sweeps give what the procs that go id by id give. |
| `sweepPred_fails_past` | `SWEEP_STEPS` is exact: one step more and a Delta sweep overflows. |

The false flags of `wire/watch/watch.odin`, in `FlagProofs.lean`:

| Theorem | Says |
|---|---|
| `honest_flags` | A player whose chance to hit is never over `honest`, whatever came before, gets on average at most one flag of a signal in `flag_hours` x signals of play, repeats at half the evidence included. |

It is about exact numbers; the Odin score is an f32 and drifts by less than 0.001 in the test. It
says nothing about whether real players stay under `honest`: that is measured, not proved.

## When to add one

Use a proof for a small pure integer proc whose bound is subtle and whose inputs are too many to
try them all: packing, wrapping, rounding, overflow limits. A short recurrence whose promise is about
rare events or every possible history, which no test run is long enough to show, is worth one too.
Keep tests for everything else. Large state machines, memory, SIMD code and speed are out of reach of
this setup.

To add one here: model the proc in a `.lean` file, integers on the same machine types, prove the bound, and let
`check.sh` compare the real proc with the model. Then change the Odin proc on purpose and see the
script fail.

## In another project

`tools/proofs.sh DIR` checks the proofs of any directory by the same rules. `DIR` holds:

- `*.lean` files, which can import each other by name. Subdirectories are not read.
- `check.sh`, executable, which runs the Odin side and exits nonzero when it differs. It gets
  `$LEAN` and `$OUT`, a scratch directory that holds the compiled files and is deleted afterwards.
- `compiler_trust.txt`, only if rule 3 needs it.
