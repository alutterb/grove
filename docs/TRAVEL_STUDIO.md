# Follow an actor between floors

Open **Paths** above the viewport or **Project → Actor routes**. In Studio's full editor, you can also enter `Inspect routes.` in **English** and select **Preview**. This works offline. The inspector uses the current proposal when one is open and otherwise reads the saved world.

## Two paths through one crossing

1. Start with a new project. Enter `Open the Lantern Exchange example.` and preview the [example](../examples/travel/lantern_exchange.txt). Choose **Inspect actor routes** before committing the proposal.
2. Enter `Inspect Ari's patrol.` in the inspector. Select the first stop for a view of Ari on the bridge, four metres above ground. Drag the distance slider back to the climb. Switch between **Orbit**, **Plan** and **Follow**, then press **Play**. **Fit** reframes the route.
3. Enter `Inspect Neri's route.` and seek to 9 m. Neri passes below the same crossing at ground level. The elevation profile separates locations that overlap in a plan view.
4. Enter `Check Ari's route to Crossing.` to test a trip from Ari's starting position to the centre of the bridge. A one-off trip leaves the authored patrol unchanged.
5. Return to the proposal and accept it. Preview `Set the elevation of Crossing to 7.` and inspect Ari's patrol again. The first stop is still at 4 m. Grove marks the broken leg while Neri's ground route remains open. Discard the proposal to restore the bridge.

**Select in scene** returns to the editor with the actor selected. The profile shows distance walked and height. Portal transfers add no walking distance. The viewer draws a local window of the active zone and moves the selected actor for inspection. Playback skips waiting, clock changes and behavior switches. Estimated travel time comes from path length and walking speed.

## Inspect a daily routine

Preview these lines together in the example.

```text
Schedule Ari at 08:00 to Crossing for Carry.
Schedule Ari at 18:00 to East for Rest.
```

Open **Paths** and enter `Inspect Ari's schedule.`. The route visits both destinations and returns to the first. With a schedule enabled, `Check Ari's patrol.` reports that another behavior takes priority. Discard this proposal before running the original patrol checks.

Use `Inspect Ari's reaction.` for an actor with a configured reaction. This shows the route from spawn to the reaction destination without setting the triggering flag. `Inspect Ari's route.` chooses a schedule, then a patrol, then a reaction in that order. Where names overlap, use record identifiers such as `Inspect actors.ari's route to props.crossing.`.

## Keep the route working

**Run check** in the inspector checks the visible proposal or saved world once. To keep an expectation across edits, open **Project → Game checks** and run or save one line per check. The [example suite](../examples/travel/lantern_exchange.checks.txt) adds world and landing checks.

```text
Check Ari's patrol.
Check Neri's patrol.
Check Ari's route to Crossing.
```

| Check | What a pass establishes |
| --- | --- |
| `Check Ari's patrol.` | The route planner found every leg and a fresh simulation visited the stops in order, including a return to the first stop for a multi-stop circuit. |
| `Check Ari's route to Crossing.` | The actor can path from spawn to the named surface under starting conditions. |
| `Check Ari's schedule.` | The actor can path from spawn through the schedule and back to its first entry under starting conditions. Arrival times and behavior changes remain untested. |

The patrol check simulates one actor in isolation at ten steps per second for up to 600 simulated seconds. Waits count. Higher-priority behavior can interrupt the patrol. This test excludes crowd interference and player actions. Use a play session to evaluate those interactions. A failed search can reflect an unsupported stop, insufficient clearance, a closed passage or a search limit. Check the first failed destination and its height before changing the entire route.

See [Game checks](CHECKS_STUDIO.md) for saved suites and [player routes](LEVEL_ROUTES.md) for player movement tests. Run the built-in Studio regression test from the project directory with `godot --headless --script tests/travel_studio_test.gd`. For a rendering test, open a graphical session, create an output directory and run `godot --resolution 1440x900 --fixed-fps 20 --script tests/travel_studio_test.gd -- --capture /absolute/output/directory`.
