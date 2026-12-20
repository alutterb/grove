# Seeded session tests

From the Godot project folder, generate sessions, export a fixture, then replay it independently.

```sh
godot --headless --no-header --script tools/fuzz.gd -- --input examples/last_relay.json --text "Fuzz 32 sessions of 80 steps with seed 123" --report run-123.json
godot --headless --no-header --script tools/fuzz.gd -- --replay run-123.json
```

A design brief is also a valid input. To stress the clock and actors, run

```sh
godot --headless --no-header --script tools/fuzz.gd -- --input examples/tidewatch.brief.txt --text "Fuzz 12 sessions of 64 steps with seed 101"
```

Without options the tool reads `world/game.json` and runs 16 sessions of 64 steps with seed 42. Omitting `--report` prints summary JSON without writing files. Set `--report` to a new filename ending in .json to keep the full replay. The file includes the entire authored world, so review its contents before sharing it.

## What each session checks

The first session uses the requested seed. Each subsequent session adds one. Repeat a specific session by using its seed and original step count. A private random generator prefers less-used actions per region and conversation. Sessions stop early if no action can run. A world with no interactive content can legitimately return zero steps.

| Recorded operation | Runtime behavior |
| --- | --- |
| `build` | Select a preset when enabled |
| `use` | Activate scenery, collect a pickup or enter a portal |
| `talk`, `choose`, `leave` | Converse with available actors using original choice indices |
| `item` | Equip, unequip or consume an eligible item |
| `hit` | Apply one logical attack to a living enemy in this region |
| `wait` | Advance schedules, navigation and faction drift by 1, 4 or 12 quarter-second ticks |

The tool checks the runtime save validator after every accepted action, including inventory, health, equipment, enemy status, builds, ammunition and simulated actors. It also checks that XP and time never go backwards, goals advance by at most one step, and defeated enemies and collected items stay gone. Rejected operations must leave state unchanged. A clean rejection increments `rejections` and stays out of the legal trace.

Each accepted trace plays back from a fresh state. A SHA-256 digest checks the final state. Invariant failures stop generation and trigger up to 48 deletion trials to find a shorter legal trace with the same failure. The original trace and the reduced candidate are kept. A divergence during replay stops the run. Exit code 1 indicates invalid input, a failed invariant or replay divergence. Replay checks the recorded sequence, legal actions and final digest. It does not authenticate the author of a fixture.

## Bounds and interpretation

Choose 1–256 sessions of 1–512 steps, at most 16,384 steps total, and a seed from 0 to 999,999,999. Single-file inputs and briefs are capped at 16 MiB. [Partitioned projects](PARTITION_TOOLS.md) can use up to 128 MiB. Exported fixtures retain a separate 32 MiB limit. Preserve the JSON field order for exact actor update order and use the same Godot and Grove revisions for deterministic comparisons.

The simulation treats every location in the current region as reachable and every actor there as active. Only wait actions advance time. Hits exercise logical combat and rewards. Movement, aiming, enemy retaliation, rendering, disk saves, custom point allocation and player skill require separate tests. Coverage counts can show an unvisited region, but random sampling cannot prove a route is impossible. Use the campaign audit for dependency analysis and the controller walkthrough for physical routes.

Run `godot --headless --no-header --script tests/fuzz_test.gd` for the fixed five-game regression suite.
