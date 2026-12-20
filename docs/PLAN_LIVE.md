# A mixed project with a live local planner

Three English paragraphs were written and sealed after the planner was frozen. The evaluator read its public behavior and supported vocabulary before writing the paragraphs. The planner did not have the challenge texts while it was being built. This is a small test within a supported range of requests.

## Setup

The [live probe](measurements/plan_live.gd) runs twice against the same local Qwen2.5 Instruct 1.5B GGUF. The [verification guide](TESTING.md) lists the exact weight fingerprint. Each round starts from a copy of the [previous trial’s](PLAN_TRIALS.md) nine-zone project after 28 English edits. Each approved proposal is committed and reopened before the next request. A held or invalid proposal cannot replace the project. The harness simulates approval after comparing the proposal with fixed expected fields. An actual user still reviews and chooses whether to apply a proposal in Studio.

1. **Prose trip.** The local director identifies two destinations in a paragraph. Grove binds source colors and objects to the destinations and verifies the ordered return. The probe requires the expected new zones, both pairs of travel links, objects, colors and goal steps.
2. **Mixed delivery.** Structured English defines a new delivery across three places. The planner must delegate one exact sign quotation and one material edit to the live writing and texture roles. It must add the return travel needed to finish, award exactly 17 XP and preserve the earlier trip.
3. **Ambiguous target.** Two old records have the requested display name. Even though the first placement can be compiled, the planner must stop the whole request, ask for disambiguation and avoid sending anything to the model.

All accepted operations must reconstruct the proposed world. No existing field may change. The probe separately replays the logical route, checks the physical player result against the exact draft and compares successive world hashes across the two rounds. Timing includes planning and rehearsal on a shared CPU host. A short repeated run cannot predict the success rate on unconstrained language, other weights or longer projects.

## Review a proposal

Open [the tracker](Grove-Progress.html#review) to compare the delivery request with all fourteen additions. The [live report](measurements/05I-plan-live.json) includes the returned model text, both trials and the delivery changes reconstructed from the recorded responses. The reconstructed draft matched the live draft’s fingerprint in both runs. Example paragraphs are public once released.

To evaluate a fresh paragraph, write down the intended outcome and the records that should stay untouched before you plan. Compare the proposed dependencies, names, appearance, dialogue, interactions, return travel and rewards to that expectation. Check any inferred behavior, particularly when a requested verb might imply a visible change. Try a second run from the same starting revision and compare the edits. Record the paragraph, model, revision, differences, playtest results and your decision. A correct refusal protects the project but does not count as a completed design. The human acceptance check for G10 remains open.

## Repeat in 05J

The [05J rerun](measurements/05J-plan-live.json) passed 180 checks across the same six trials. These prompts are now known. This rerun checks for regressions on that set. It does not expand the original sample of unseen requests.

## Recorded run in 05I

Godot 4.8 completed 180 checks with no failures on the first execution. Each round produced two verified proposals and one expected refusal. Both rounds had identical draft fingerprints, identical model responses and identical player travel. Across both rounds the six model calls and four physical runs were part of a 33.419-second trial including fixture setup. The table shows each planning request’s elapsed time and distance.

| Paragraph | First round | Second round | Model calls per round | Godot result per round |
| --- | ---: | ---: | ---: | --- |
| Prose trip | 6.380 s | 5.931 s | 1 | 36.217 m and 949 physics ticks |
| Mixed delivery | 9.249 s | 9.260 s | 2 | 36.939 m and 1,094 physics ticks |
| Ambiguous target | 0.049 s | 0.099 s | 0 | Stopped before applying or testing |

The director identified Meadow and Quay in the requested order. The second paragraph reached both live specialists. The sign read “Follow the river to the mill.” and the crate received a wood surface. The delivery initially lacked a return path. Grove added two return passages and repeated the route check. The player completed the delivery, and the separate logic replay verified the 17 XP payment. The final request stopped because “Marker” identifies more than one previously saved sign.

In the log, `draft` fingerprints cover the proposed in-memory world. A subsequent `before` fingerprint covers the reopened document. JSON reloads whole numbers as floating point in Godot, so these fingerprints can differ across a save boundary. The harness compares the reopened fields to a JSON round trip of the expected world and compares like-for-like fingerprints between rounds.

## Reproduce

With the [local bridge](MODELS.md) serving the tested weight under the name `qwen15.gguf`, run the following from the Godot project folder.

```sh
godot --headless --script docs/measurements/plan_live.gd -- --live qwen15.gguf
```

The `PLAN_LIVE` line contains per-request outcomes, model calls, time, assigned roles, repairs, trial summaries and diagnostics. The challenge digest is SHA256 `f3721ebb333b6c2d92ad7d70f69cd2c1869455d468d105a58e024161fd8459f9` for the UTF-8 paragraphs joined with a single LF and no trailing newline.
