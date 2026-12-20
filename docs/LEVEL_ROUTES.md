# Prove a route with player controls

In a blank project, preview `Open the Tides example.` in English and apply it. Choose **Project → Game checks** and paste these checks.

```text
Check the world.
Check the landings.
Check component Moon.
Walk to Passage then (0, -10) at elevation 0 then Steps then Sunrise then Promenade then Lookout then Crossing then (-11, 0) at elevation 4 within 35 seconds.
```

Choose **Run checks**, then **Save checks**. In the recorded test the walk took 22.13 game seconds. The player passed the same horizontal location at ground level and four meters up. The last stop leaves room for the pearl, which is solid.

## See a regression

Apply `Remove the right door from Observatory.` and request `Run game checks.` again. The eighth leg fails at the wall. Choose **Undo** or apply `Add a right door to Observatory.` and repeat. The game checks run in a private Godot process on a snapshot. They leave your player, project and saves alone. [Compare the recorded results](Grove-Progress.html#plays8).

A separate `Walk to Crossing within 10 seconds.` fails at ground level. Following a straight line from the start takes the player into the passage under the bridge. Name the stairs and turning points to describe the intended approach.

## How Grove interprets a walk

- Each line starts at the game's start. It stays in that zone. Use up to 24 stops and a budget of 1 to 120 game seconds. The suite can contain four physical runs and 32 total checks.
- Separate stops with `then`. Use a unique prop name or ID for its center. On a ramp or staircase this selects the height halfway up. A roof needs an explicit point such as `(2, -7) at elevation 8`. Positions use horizontal X and Z in meters. The elevation is absolute Y.
- Grove turns and walks toward each stop using the game controller, then briefly waits for the body to settle. Each stop requires floor contact, horizontal error at most 30 cm and vertical error at most 18 cm. Physics runs at 60 ticks a second. Time spent turning counts.
- This checks a particular route. A failed approach can indicate a missing waypoint, an obstructed straight segment, an impossible height or an insufficient time budget. An alternate route might work. Use open points next to solid props. For interactions and goals, see [Game checks](GAME_CHECKS.md).
- `Check the landings.` checks starts and portal arrivals against terrain and authored walkable surfaces. It looks for drops greater than 15 cm, below-ground positions, nearby room walls or railings, and low overhead slabs. This geometric check cannot certify every collision, sloped rail, door lintel or obstruction. A deliberate drop is allowed when you apply a design.
- For travel across zones, verify each arrival and use a dedicated playthrough. The [Kiln export](LEVEL_STUDIES.md) demonstrates travel at an elevated portal. Existing automatic goal search uses terrain-based paths. Keep explicit upper-floor walks separate.

## On your own design

[Choose one of 48 tower variants](Grove-Progress.html#tower8). **Design** gives the English request. **Route check** gives the corresponding test. Run it once before and once after changing the floor you selected. For a 12-story tower the final stop is the center of the top room at 44 m. The roof is at 48 m.

[Back to the guide](../README.md) · [Building commands](LEVEL_ENGLISH.md) · [Floor inspector](LEVEL_STUDIO.md) · [Test records](measurements/08-routes.json)
