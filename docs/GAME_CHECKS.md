# Keep a game playable as it changes

For a walk through stacked spaces, use [height-aware player routes](LEVEL_ROUTES.md).

A saved check records something that should remain true after future edits. The new project starts with **Check the world.** This validates the saved design, including record references, partition pages and configured geometry limits. Every suite checks the design before testing any specific expectation.

## Try one change

1. Start with the empty sky, apply [Return Signal](PLANNING.md) from the command line, then open the full Grove editor. The sample creates a trip through two new places and back.
2. Choose **Project → Tools → Game checks** or enter `Open game checks.` in English. Replace the list with the following lines.

```text
Check the world.
Expect a lantern named Sol in Grove.
Expect a console named Pulse in Pier.
Keep at most 12 props.
Complete Return Signal within 60 seconds.
```

3. Select **Run checks**. Godot starts a separate player for the trip. Inspect the elapsed game time, distance and locations. Select the line number beside a result to revisit its instruction.
4. Change the deadline to **1 second** and run again. The trip should fail after 60 physics ticks. The world and its Undo history stay intact.
5. Restore the 60-second limit, run again and select **Save checks**. Later, enter `Run game checks.` in English to repeat the saved suite. To record a known regression deliberately, use the second confirmation when saving a failed run.

Checks live in `world/checks.txt`, next to `world/game.json`. Keep this text with the game and its partition pages when moving the project. Switching to a different sample or undoing an edit can make a saved expectation fail. The suite stays in place until you change it.

## Save a route or a design requirement

[The Rain Organ checks](../examples/production/rain_organ.checks.txt) include two complete rehearsals and a test of the first choice’s link to a final gate. Use `End rehearsal.` to end a route in a list. For a single route in English mode, omit that final line. Read the [continuity walkthrough](CONTINUITY.md) to experiment with a deliberate dead end. The logical test is independent of frame rate and does not prove the collision geometry can be crossed.

## Borrow a set of checks

The [example picker](Grove-Progress.html#starter-checks) contains a tested set of four lines for each of the 14 projects. It works offline. In a spare copy of Grove, [preview the matching brief](BRIEFS.md#preview-a-sample-brief) and apply it. For Last Relay, choose **Project → Open sample (Last Relay)** instead. Open Game checks and paste the four lines. Run them before saving. Applying a sample changes the working game.

For example, apply the [Prism Garden brief](../examples/prism_garden.brief.txt) and try [its checks](checks/prism_garden.txt). The first line validates the world. The next two look for the Kiln console and limit the number of props in the Conservatory. The last line asks a player to complete Bloom within a minute. Rename Kiln and run the same suite again to see the name check fail. Undo the rename and run the suite once more.

[The plain text files](checks/) use the same base names as the example briefs. One line can specify a requirement, such as `Expect an actor named Mina in Sun Court.` Change these names when adapting the checks to another game.

## Write a check

Use one instruction per line. Capitalization and the final period are optional. These are offline English patterns and need no model. Change names, counts and locations to match the game.

| Example | What it checks |
| --- | --- |
| `Check the world.` | The saved game loads, records and links validate, and scene geometry respects its configured limits. A valid graph alone cannot establish that a player can reach a target. |
| `Expect a lantern named Dawn in Hall.` | Exactly one lantern with that name exists in Hall. Use `prop` for any prop kind. `lamp` also means lantern. |
| `Expect a sign called "Light in the Fog" in Hall.` | Quote a name containing the word “in” to separate the name from its location. |
| `Expect an actor named Ada in Brine Point.` | Ada’s authored starting zone is Brine Point. This does not simulate a later schedule. |
| `Expect a prop named props.sun in zones.hall.` | The object ID and zone ID still match even after display names change. Use exact paths when names collide. |
| `Keep at most 50 props.` | The whole project contains no more than 50 props, including portals. |
| `Keep at least 1 actor in Hall.` | Hall starts with one or more actors. |
| `Keep exactly 3 zones.` | The project has exactly three zones. |
| `Complete Opening within 60 seconds.` | A player can complete the named goal, or a quest with one terminal stage, within the stated game time. |
| `Complete goal.opening within 60 seconds.` | Select the exact goal ID when several names match. |
| `Complete low_water.done within 90 seconds.` | Reach a specific quest stage. For multiple endings, add one line per intended outcome. Each starts fresh. |

Counts support props, actors, enemies, zones, goals, quests, items and factions. Counts of props, actors and enemies can be scoped to a zone. Item counts refer to definitions in the project. The player’s inventory depends on its actions.

Use up to 32 instructions, including at most four playthroughs. Choose 1 to 120 whole seconds per playthrough. Each line can contain up to 512 characters. Save as UTF-8 within 16 KiB. Empty lines and lines beginning with `#` are ignored. Unsupported syntax or duplicate instructions stop the whole suite before playback. A missing object or a failed deadline counts as a failed expectation, and other checks still run.

## Run the saved checks directly

Run this from the directory containing `project.godot` with desktop Godot 4.8.

```sh
godot --headless --no-header --script tools/game_checks.gd
```

The process exits with zero on success and one on a failed suite. Look for the line beginning with `GROVE_CHECKS`. Its JSON includes the verdict and per-line results. For a completed run, `revision` identifies the source file or partition manifest and `world_hash` identifies the decoded game. The player uses a private copy and starts with fresh save data. A changed file or changed partition page invalidates the run.

Playthroughs use real movement and interaction inputs at 60 physics ticks per second. A successful trace includes the objective, tick count, distance, interactions and a trace signature. A blocked route can also reflect a limit of the automatic player or search budget. Inspect the failed step before changing your game. Simulated seconds cannot establish rendering speed on a device.

The engine’s [verification suite](TESTING.md) separately checks the checker against disposable worlds. Run `python3 tools/verify.py --only game_checks_test` for name collisions, changes during a test, invalid input, cancellation, repeated trips, partitioned worlds and a delivery with dialogue.

## Testing prop behavior

Run `Check component Clockwork.` at suite level for its definition tests. In a rehearsal, use `Expect component Knob count is 2.` to check the current value. `Advance components by 20 ticks.` advances just the component clock by one second. Other gameplay timers remain paused. See the [full knob and gate exercise](COMPONENTS.md).
