# A project after 36 design revisions

How do you know a small change still works several chapters later? In this trial an exhibition opens with a pair of blue lanterns. Twelve rooms get new signs and surface treatments. The lanterns move across the floor. At closing time, Grove needs to walk the original route again and complete a longer trip home.

The [fixture and checks](measurements/plan_long.gd) exercise full editing on an existing partitioned world. The [recorded run](measurements/05I-plan-long.json) contains the counts, timings, refusal reasons and individual walks.

## What changed

| Revisions | Direction | Checks |
| --- | --- | --- |
| 1–12 | Add a lantern in each room, direct each host’s expression, set the room description and give the new prop a wood texture. | Create Opening and walk it across two rooms. |
| 13–24 | Revisit each lantern by name or ID. Change its color, texture and rotation. Update each guide sign with a quoted, two-sentence caption. | Retain the route to Opening and preserve the exact quoted text. |
| 25–36 | Relocate the lanterns, direct the hosts again, change the descriptions and recolor the guides. | Create Closing, finish it across three rooms, return to the starting room and repeat Opening under a 55-second limit. |

The first request illustrates the sentence boundaries, including punctuation inside a quotation.

> Add a blue lantern named Beacon0 in zones.main at (2, 0). Set the description of zones.main to "Gallery 0. Evening program." Make Host0 look curious at 50 percent. Give Beacon0 a wood texture.

The 36 accepted paragraphs contain 147 instructions. Each pass visits all 12 rooms in a different order. The design grows from 802 to 814 props and from 156 to 168 object pages. The exhibition is an optional test fixture. It uses no combat, inventory, progression or journal.

## How the result is checked

- **Every field.** The fixture constructs the expected world directly from its own tables and values. It checks the entire proposed world, the independent replay of the operations and the copy reopened from disk after every commit. JSON numbers are normalized to handle integer and floating-point round trips.
- **Unrelated content.** A separate fingerprint covers 768 existing exhibits. Their captions mention names and identifiers that later occur in edits. The test checks this fingerprint on each proposal, undo and redo.
- **Movement.** For each of the three physical trials, a separate headless Godot process navigates using player input. The harness checks the exact interaction sequence, the objective, positive traveled distance and input counts, elapsed game ticks, time limit and draft identity. Other accepted edits use the logical route checker. The 26 route witnesses include repeated checks of the same two objectives.
- **Rejection.** Four extra paragraphs exercise a protected target, duplicate names, unsupported wording and conflicting colors. The second sentence must fail each time. No candidate may be returned, and both the in-memory world and disk revision must stay unchanged. A second editor also prepares a valid change, waits for the primary editor to publish a different revision and attempts the stale commit. The stale write must fail.
- **Recovery.** The active session retains 24 undo slots. The harness walks back to revision 12, checks that further undo is unavailable and replays all 24 revisions. It checks the disk revision at every step and reopens the final project once more. Undo history belongs to the active session.

The [05J repeat](measurements/05J-plan-long.json) passed 546 checks on the same workload.

## Repeat the measurement

Run from the directory containing `project.godot` with Godot 4.8 on the path.

```sh
godot --headless --fixed-fps 60 --script docs/measurements/plan_long.gd
```

The test creates a temporary project under Godot’s user data directory and removes it on completion. Its final line begins with `PLAN_LONG`. Preview times include the child playtests on revisions 12 and 36. They exclude publication, reopens and the comparison against the expected world. The overall time includes all of those operations and the history traversal.

This fixture uses repeatable, structured English without a model. Its results measure editing consistency on the specified workload. Free-form language interpretation, human approval quality, larger project sizes and rendered frame times need separate evidence.
