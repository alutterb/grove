# Resident routes in Grove

Grove starts with an empty sky. A destination can be a named room or a point on a slope. You supply the important stops. A resident can choose the intermediate landings, turns and connections between them.

[English commands](TRAVEL_ENGLISH.md) · [Paths inspector](TRAVEL_STUDIO.md) · [Simulation](TRAVEL_SIM.md) · [Clearance](TRAVEL_CLEARANCE.md) · [Solver](TRAVEL_SOLVER.md) · [Examples](TRAVEL_EXAMPLE.md) · [Measurements](Grove-Progress.html#travel9)

## Edit just one routine

Preview `Open the Lantern Exchange example.` in a spare project and apply it. Enter `Inspect Ari's patrol.` and look at stop 1. The path crosses the bridge four meters above the ground. Inspect Neri to see the route underneath.

Try `Set the walking speed of Ari to 1.8.` in English. The first crossing now happens after Neri walks under the bridge. Undo the speed change. Preview `Set the elevation of Crossing to 7.` before committing it. The old approach no longer meets the deck. Check the first stop in Paths and discard the preview. To change the bridge permanently, reconnect its approaches and reissue the patrol command so the stop follows the new height.

The same data model supports guides in a gallery, workers on shifts, puzzle pieces following a timed circuit or actors responding to a switch. Try changing one actor’s schedule with [these examples](TRAVEL_ENGLISH.md#add-a-routine). A schedule can override its patrol. Use the matching schedule check when testing it.

## Choose a check

| Question | Where to look |
| --- | --- |
| Does a starting point or portal arrival have support? | Run `Check the landings.` after edits. An unsupported actor can prevent a valid save. Move it onto the intended surface. |
| Is a route geometrically connected? | Inspect the proposal with **Paths**. Check the first unreachable stop, support, doorway clearance and gate state. |
| Does the actor finish the route? | Save `Check Ari's patrol.` in **Game checks** and rerun it after edits. Use `Check Ari's schedule.` for a routine. |
| Does the timing still work with two moving actors? | Play the scene. Single-actor checks skip competition between residents. The Lantern Exchange replay samples both people at once. |
| How does it behave after export? | Run the included packs in Godot 4.8. See the measurements below to repeat the tests. |

## Morning Shift

This edit starts from the unmodified High Line example in a full editor. The companion archive includes all fourteen earlier authoring steps and this final edit. The small variant needs only the first High Line request and the following lines.

```text
Name the game Morning Shift.
Start in Main at (7, 74).
Add a cyan actor named Sol at (4, 74).
Set Sol's speed to 4 meters per second.
Have Sol patrol Span0 then Span15 then (4, -74) at elevation 0 then Span15 then Span0 then (4, 74) at elevation 0.
```

Look left from the start. Sol climbs to the first span, crosses to the far end, descends and returns. Stay near the start without blocking the path. The export contains 81 residents and 8,481 props. Sol is the new multilevel resident. The original 80 keep their existing street routines.

The [export replay](measurements/09-patrol/replay.json) saved at a height of 1.52 m, let the character move, reloaded and observed all six stops. The character spent 4,200 physics ticks outside the mounted set. The player stayed at the starting end. The game used at most 12 of its 3,090 partition pages at once. This measures the page cache, not total memory. The separate [simulation](measurements/09-patrol/study.json) recorded a route of approximately 299.55 m. The two runs have different update intervals.

## Reproduce the measurements

Use fresh output paths and a temporary user data directory. Start in the project directory. Pass an absolute path to the editable High Line manifest with its matching parts directory. To run only the tower study, pass `-` as the last argument and omit the district replay.

```sh
out="$(mktemp -d)"
export HOME="$out" XDG_DATA_HOME="$out/data"
godot --headless --script docs/measurements/patrol_study.gd -- "$out" /absolute/path/High-Line.json
godot --headless --fixed-fps 60 --main-pack "$out/Morning-Shift.pck" --script "$PWD/docs/measurements/morning_replay.gd" -- "$out/replay.json"
```

All 48 guides shared a simulation, one guide per zone. Each of four styles was tested at heights from one to twelve stories. The study checks the actor’s support after each 0.1 s simulation tick and records sampled positions for the tracker. A single story has a horizontal route. The tallest climb is 44 m. The 14.23 km total sums sampled movement over all guides. Separate game tests check loaded models, physical support, a player reaching the bell, travel through an elevated portal, changed permissions, migration and loading midway up a slope.

## Boundaries

- Named points resolve at edit time. Reissue a patrol or routine after moving a target. Terrain-only residents keep the earlier behavior. On a flat site you can opt into explicit world height with `Set the elevation of Ari to 0.`
- Multilevel navigation uses the authored surface geometry. Some offset joins or complex obstructions can defeat its search. It does not generate paths through arbitrary imported mesh interiors.
- Actors yield to the player. They can overlap other actors. Enemy movement remains separate. Vertical distance matters for witnessing an event, but a floor is not an acoustic barrier.
- The supplied software-rendered and headless runs measure correctness in these scenes. A large production still needs performance testing on target devices, independent review and longer creative playtests. Configured model behavior depends on the model.

