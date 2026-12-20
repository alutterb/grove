# Timed objectives

Use **English** from an empty project. Each line edits the design. During play, the named objects control individual clocks. A deadline belongs to one goal and follows it across scenes.

## Try a rhythm puzzle

```text
Disable combat, inventory, journal and progression.
Add a sphere called Bell at (1, 6).
Add a console called Replay at (-1, 6).
Add a goal called Echo: use Bell then use Bell.
Give it a time limit of 0.5 seconds.
Restart Echo by using Replay.
When Echo expires set silent true.
When Echo restarts set silent false.
When Echo is complete set ringing true.
```

Tap Bell twice within half a second to set `ringing`. Miss the second tap and `silent` turns on. Use Replay to begin another attempt. The new clock starts immediately, so increase the duration for a walking route. This example uses no adventure modules.

## Try a route through two scenes

Start in a new blank project and paste the following lines together.

```text
Add a scene called Gallery.
Add a portal called Lift in Main at (0, 1) to Gallery at (0, 5).
Add a portal called Exit in Gallery at (4, 2) to Main at (0, 7).
Add a console named Switch in Main at (2, 5).
Add a lantern named Signal in Main at (-2, 5).
Add a console named Hold in Gallery at (2, 3).
Add a console named Continue in Gallery at (2, 1).
Add a console named Abort in Gallery at (-2, 3).
Add a console named Reset in Gallery at (-2, 1).
Add a sphere named Lens in Gallery at (0, -2).
Add a quest called Exposure.
Add a stage trying to Exposure: Align the lens.
Add a final stage late to Exposure: The light faded.
Add a final stage aligned to Exposure: The image appeared.
Add an objective called Visit: enter Gallery.
When Visit is complete set visited true.
Add an objective called Beacon: use Signal then enter Gallery then use Lens.
Give Beacon a deadline of 30 seconds.
Start Beacon at Switch.
Pause Beacon at Hold.
Resume Beacon at Continue.
Fail Beacon at Abort.
Restart Beacon at Reset.
When Beacon fails set missed true and set Exposure to late.
When Beacon restarts set missed false and set Exposure to trying.
When Beacon is complete set Exposure to aligned and give 8 xp.
```

1. Use Switch, then Signal, then Lift. Entering Gallery completes Visit and advances Beacon. Visit stays complete even if Beacon fails.
2. Use Hold. The clock stops and using Lens gives no credit. Resume with Continue and run out of time, or use Abort. Exposure ends at `late` and `missed` becomes true.
3. Use Reset. Exposure moves to `trying` and the 30 seconds begin immediately. Use Exit, Signal, Lift and Lens in that order. Exposure ends at `aligned` and the player earns 8 XP.
4. Save and reload. Abort, Reset and Lens cannot reopen the completed objective or pay it again.

## Revise the rules

| English instruction | Result |
| --- | --- |
| `Set the deadline for Beacon to 1.5 minutes.` | Keep the controls and change only the duration. |
| `Suspend Beacon by using Hold.` | Choose a pause object. |
| `Remove the start control from Beacon.` | Begin on the first accepted step of this chain. |
| `Remove the restart control from Beacon.` | Make failure final for this run. |
| `Clear the failure effects for Beacon.` | Keep failure without setting flags or stages. |
| `Clear the restart effects for Beacon.` | Remove the authored recovery writes. |
| `Remove the deadline from Beacon.` | Keep ordinary steps and completion rewards. |

## Rules and limits

- The duration range is 0.01 to 86,400 seconds. Time comes from live play. Changing the day cycle has no effect. Saving preserves remaining time, step count and phase. Changing a timer definition or its goal ID requires a new run.
- Without a start control a single-step goal starts at spawn. Longer chains start when the first eligible step succeeds. With a start control the player must meet the goal requirements and activate that object before step one. An active control takes precedence over a step on the same goal in the same interaction. Use a different object for each control.
- Pausing blocks time and step progress. A resume control is needed to continue a paused run. Manual failure works during play or suspension. Expiry and manual failure both clear partial steps. Only failed runs accept restart. Completed runs are final.
- Restart restores the clock and clears goal progress. Other world changes survive. Use repeatable objects or portals for retry routes. Already collected pickups and defeated enemies stay consumed. Place the restart object where a player can reach it even after failing early.
- Failure and restart write only flags and quest stages. Set both explicitly if a retry should undo a flag. Each instruction replaces the previous effects for that outcome, so join several assignments with **and**. Reserve numeric rewards and inventory changes for completion.
- A conflicting write in a player interaction rejects the entire interaction. If two clocks expire simultaneously and assign different values to the same flag or stage, both clocks fail and the conflicting batch of effects is skipped with a message. Separate expiry times apply in order.
- The route checker reasons about event order. It cannot prove that a player can physically reach a target before the deadline. Playtest traversal and interaction times.

## Reproduce the checks

Run from the Godot project folder.

```sh
godot --headless --no-header --fixed-fps 60 --script tests/deadlines_test.gd
```

The suite compiles both examples from English, traverses both scenes and checks saved attempts in each phase. It replays the successful, expired and restarted routes. A live controller test uses physics frames to verify menu suspension, expiry and the waypoint to the restart control in another scene. Further checks cover conflicts, invalid definitions and inconsistent save data.
