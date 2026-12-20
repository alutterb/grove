# Autonomous 3D walkthroughs

Use a walkthrough to check whether a player can actually finish a named objective. A logical route can exist even when a wall blocks every usable approach to a switch. This test launches the game, steers the player and checks the resulting objective state.

## Try an authored world

Run these commands from the Godot project folder. Replace `godot` with the path to your Godot 4.8 executable if needed.

```sh
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- examples/signal_atlas.brief.txt "Complete Finish within 60 seconds" --report survey.json
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- --replay survey.json examples/signal_atlas.brief.txt
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- examples/salt_line.brief.txt "Reach low_water.done"
```

For your own game, replace the input with a Grove `.brief.txt` or a validated world `.json` and name one goal or quest stage. A brief compiles against an empty project. Use an exported world when your edits depend on existing objects. The runner stages a private copy and directs automatic saves to a temporary folder. A normal run removes that folder and leaves the source and player saves intact.

Instructions start with **Complete**, **Reach**, **Test** or **Play through**. Use a goal name, `goal.ID` or `QUEST.STAGE`. For example, `Test the goal Open the Observatory within 30 seconds.` The deadline is 1–120 seconds of simulation at 60 physics ticks per second, default 60. Ambiguous names and unknown objectives fail before launch. Omit `--report` to print the result only. Report paths must be new `.json` files.

## Generate an unfamiliar layout

```sh
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- --seed 980924000 "Play through Finish"
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- --seed 173 "Complete Finish within 1 second" --report timeout.json
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- --replay timeout.json
```

Each seed (0–2147483647) varies the starting point, target, three rotated dividers and six crates. The navigator receives no generated waypoints. The last two commands deliberately return 1. A matching failure replay has `matched: true` and `passed: false`.

| Exit | Meaning |
| --- | --- |
| 0 | Objective reached, with matching replay if requested |
| 1 | Objective failed or the solver exceeded a bound |
| 2 | Invalid request, I/O error, changed source or engine, or replay divergence |

Read `reason` first, then the last entry in `events` for the action and its starting and ending zone, position, tick, panel and current target. `inputs` records [tick, Godot key code, 1 for press or 0 for release]. Distances count horizontal movement in meters within a zone. `legs` counts walking segments. `turn_ticks` counts requested horizontal turns during aiming, excluding small steering corrections.

Replay recomputes the route with the same engine version, canonical world hash and instruction. It compares a digest of the outcome, reason, action observations and keyboard trace. Use the same build, operating environment and fixed frame rate when investigating differences. The runner reads no file paths or executable commands from the report. Authored runs require an explicit world path on replay. Keep the original world with the report.

## What the test proves

The logical explorer proposes a sequence of actions. For each destination the driver searches a half-meter grid from the current player position. It checks live colliders and sweeps a capsule across edges, takes a clear shortcut of at most seven meters and replans. Before pressing E it checks visibility and the game's actual selected target. Movement, aiming, interaction, closing notes and choosing dialogue or build options use keyboard events. Zone travel goes through ordinary portals. Success requires observing the requested state in the running game.

On a heightfield, the driver samples the configured slope, raises its capsule to follow the ground, checks each sweep in segments up to 35 cm long and aims relative to the target elevation. Try `godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- examples/ridge_house.brief.txt 'Complete Trail within 60 seconds'` to climb a hill and enter a building. The controller works best on small layouts. The search allows 13 meters of detour outside the rectangle joining the player and target, 12,000 expanded nodes per search, 160 walking segments and 80 logical actions. Narrow passages, streaming, crowds and moving targets can foil this policy. The solver tries one logical plan and supports keyboard choices 1–9. Stations use the first nine numbered deals. A wait action advances until the next deadline expires. Combat, jumping, climbing, waiting for a scheduled arrival and arbitrary scripted puzzles need other policies. Failure calls for investigation and does not prove that the game is unwinnable.

Run the regression suite with `godot --headless --fixed-fps 60 --script tests/walkthrough_test.gd`. It checks ten generated courses, authored travel, dialogue, streaming, private autosaves, a sealed console and its reopened route, deadlines, trace reproduction and changed-world rejection.
