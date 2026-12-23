# Proofs

Lean 4 proofs about small pieces of Odin arithmetic. Nothing here ships or is needed to build.

`tools/proofs.sh` takes about 5 seconds and does two things:

1. Checks the proofs. A hole (`sorry`) or an axiom beyond Lean's three standard ones fails it.
2. Runs the model on 120,000 inputs and compares the Odin procs with the results. The proofs are
   about the model, which is written by hand; this step is a test, not a proof, that the code
   still does the same.

`example/build.sh` runs it after the wire tests. Without Lean the script says so and exits 77, and
the build goes on. CI has no Lean, so it skips the step.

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

## When to add one

Use a proof for a small pure integer proc whose bound is subtle and whose inputs are too many to
try them all: packing, wrapping, rounding, overflow limits. Keep tests for everything else. State
machines, memory, SIMD code and speed are out of reach of this setup.

To add one: model the proc in a `.lean` file on the same machine types, prove the bound, end the
file with a `#print axioms` line for each theorem, and write its inputs and results in an oracle
that an Odin test compares with the real proc. `tools/proofs.sh` names its files, so add the new
ones there. Then change the Odin proc on purpose and see the script fail.
