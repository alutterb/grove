# Independent English planning trial

An evaluator wrote nine requests before the planner and its results were available. The implementation authors knew the supported forms and broad types of challenge. They did not receive the nine paragraphs. The [test source](measurements/plan_trials.gd) includes the exact wording, expected records and a fixed digest. These requests are now public. Use a fresh set to evaluate generalization after changes.

## What was tested

The trial runs each request twice through the same offline planner. Each run starts in its own disposable project. Four requests should build playable additions. Five should stop before applying anything. The second run should agree on the decision and, for a successful build, produce the identical world. Repeat runs exercise reproducibility. They do not count as extra unseen requests.

For two builds and two refusals, the source is an existing partitioned project with nine locations, 305 props, an existing goal and two different records sharing a display name. The harness commits 28 distinct English edits, exceeding the 24-entry undo history, then reopens the project. Each challenge branches independently from that saved state. The remaining cases use an empty sky.

To pass a build, Grove must preserve the source, create exactly the expected records, keep all previous records and global settings unchanged, and satisfy separate checks for the particular request. Those include ordered actions, quoted text, reward amounts, a gate and any needed return travel. The proposal must include at least two specialist roles. Replaying its operations must reconstruct the preview.

The harness independently rechecks reachability. Every new final objective must have a passing Godot run with actual travel, physics steps and the draft’s fingerprint. An accepted draft is committed once to the private project. Reopening, undo, redo and rejection of a stale write are checked against exact world contents. For a refusal, both the in-memory world and the disk revision must remain unchanged.

## Results on Godot 4.8

All nine decisions matched expectations on both passes. Across the two passes, 425 assertions passed. Eight proposals survived commit, reopen, undo, redo and rejection of a stale write. The ten successful physical runs totaled 201.668 meters and 5,372 physics ticks. Each distance below is for one pass.

| Request | Expected behavior | Observed in both passes |
| --- | --- | --- |
| Noon Bell | Provide a return from the last stop of an outward route | Two missing return links were added. The player completed the sequence in 36.217 m. |
| Sound Check | Resolve a goal and text edit written before their targets | The sign kept both sentences. The player used both consoles in order over 12.958 m. |
| Second Edition | Retrieve a stencil and bring it back through two areas | Return travel was repaired. A 35.113 m run reached the paid final stage. |
| Sprout and Watering | Unlock the nursery after using the seed | The first objective took 3.528 m. A separate 13.018 m run included that prerequisite and completed the second objective. |
| Duplicate display name | Ask for a unique reference | The second sentence stopped the proposal and identified the ambiguity. |
| Protected sign | Prevent an edit to a locked record | The conflicting change to Copper stopped the proposal. |
| Locked destination | Preserve the unsatisfied gate | No path to the goal was found. The planner left the gate intact. |
| Unsupported sound design | Decline an unrecognized instruction | The whole proposal stopped, including the earlier placement. |
| Missing object | Report an unknown target | The goal failed to resolve its target and no route was saved. |

### Evaluator correction

The initial harness recorded 34 failed comparisons across 401 assertions. Godot reopens JSON numbers as floating-point values. The harness compared nested dictionaries containing the original integers to reloaded dictionaries. Even the untouched starting coordinates failed that comparison. The corrected harness uses the actual opened project as the baseline and a JSON round trip of the expected candidate when checking reloaded data. The direct operation replay, disk revision, field names, ordered targets, values, and pass conditions remain checked. Correcting those comparisons also allowed the previously skipped clean-project commit checks to run.

Both evaluations produced the same decisions, world fingerprints, role lists, repair counts, diagnostic text and physical results on every case. The planner and challenge texts were unchanged between them. The figures above count only the corrected evaluation, with each paragraph run twice.

The [05J repeat](measurements/05J-plan-trials.json) passed 425 checks on the same workload.

## Reproduce

From the folder containing `project.godot`, run the command below with desktop Godot 4.8 installed.

```sh
godot --headless --script docs/measurements/plan_trials.gd
```

The last `PLAN_TRIALS` line contains JSON. Check the exit code, rejected or blocked requests, evidence for each objective, and any reported issues. A challenge that violates expectations makes the process exit with a nonzero status. A first pass means the first completed grading run, separate from startup or fixture diagnostics.

The UTF-8 paragraphs joined by one line feed and no final newline have SHA256 `d540445a714cb2c20c06cdaf527be71534cc22efcb04d21e4a828c1e13d0301a`. The initial harness had SHA256 `ccef1283af2e400ae3c9c3bb561b4a25656cce800718ed050feb07b5e2e268b0`. The corrected harness has SHA256 `0bae96cf0e8e6f99b26f88652e36e1b8335447ee7b3818c7c5640064a3bacdf3`.

The [evidence file](measurements/05I-plan-trials.json) includes the first evaluation and the corrected run.

## Scope

The challenge set covers structured English, deterministic specialist delegation, a small mixed project and physical navigation in these particular layouts. The evaluator is a separate coding agent. It did not perform human playtesting. The run does not measure open-ended language-model reliability, creative quality, repeated revisions of a complete campaign or target-device performance. A developer must still judge whether a technically valid result fits the intended design.
