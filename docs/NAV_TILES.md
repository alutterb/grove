# Walking over terrain and into buildings

Choose **Project → New empty sky**. Select **English** and **Auto**, paste this block and click **Preview**. Review the changes, then **Apply** and **Play**.

```grove
Enable navigation
Set clearance to 0.5 meters
Raise a hill named Ridge in Main at (0, -8) by 3 meters with radius 9
Set the walking slope of Main to 16 degrees
Add an actor named Ren at (-16, -8)
Set Ren's walking speed to 3 meters per second
Schedule Ren at 08:00 to (16, -8) for Survey
```

Ren goes around the ridge. Apply `Set the maximum slope of Main to 35 degrees` and start again. Ren can now go straight across the same hill. Both commands set the same limit for Main.

## Try a walkable gallery

Use a second empty world. Isa starts behind the gallery. The only outside door faces positive Z, so Isa has to walk around the building, pass through that door and cross the partition to reach the back room.

```grove
Enable navigation
Disable combat, inventory, journal and progression
Set the biome of Main to meadow
Flatten a pad named Site in Main at (0, -12) to 2 meters with radius 10
Add a gallery named Atrium at (0, -12)
Add a partition across Atrium
Add an actor named Isa at (0, -30)
Set Isa's speed to 2 m/s
Schedule Isa at 08:00 to (0, -14) for Sketch
```

Try `Give Atrium front and back doors` to open a shorter approach. The doors and partition turn with the building. A flat pad supports a level floor, but a tall pad with a short, steep transition can isolate the entire entrance. Lower it, widen the pad or move the approach.

## Tune a route

| English request | Effect |
| --- | --- |
| `Set the walking slope of Main to 25 degrees` | Set the grade limit for the zone's walkers and the player's floor angle. Choose 5–45°. The terrain default is 40°. |
| `Set clearance to 0.6 meters` | Reserve space on every side of a walker. The project range is 0.4–1.5 m, with 0.45 m by default. |
| `Set the doorway width of Atrium to 3 meters` | Change the openings in exterior walls and partitions. Leave more than twice the clearance between jambs. |
| `Disable navigation` | Skip slope and ordinary obstacle checks for simulated walks. Portal conditions still apply. `Enable navigation` restores the checks. |

If an actor stays still, first check that both endpoints sit clear of walls and steep ground. Check door width and the approach to each portal, including the arrival point in the other zone. A valid schedule sets a destination. Reaching it takes time and a walkable path. [Actor routines and streaming](LIVING.md) describes the clock and movement controls.

## How the route is checked

- Each sweep visits the 8 m navigation tiles along the segment. The terrain uses the same grid spacing, vertex elevations and triangle split as the physics mesh. Each tile samples a border wide enough to cover the actor's clearance across seams.
- If either triangle exceeds the angle limit, the whole grid square is closed. Neighboring closed squares merge into rectangles. The planner expands these rectangles and authored wall segments by the clearance and tests entire movement segments, including on coarse offscreen ticks. An oblique approach or coarse terrain grid can make a narrow trail impassable.
- Terrain tiles are independent of rendered cells. A flat world or a painted biome without elevation features needs no terrain tiles. A navigation instance keeps at most 768 terrain tiles across its zones, evicting the oldest first. A new world revision clears the tiles. Saves preserve positions and routines, and routes rebuild on load.
- One search can build up to 768 terrain tiles, expand 256 route points, inspect 256 portal candidates, cast 4,096 segments and test 20,000 boxes. If a limit is reached, the actor waits and can retry. `nav.stats()` reports `tiles`, `tile_builds`, `tile_hits`, `tile_evictions`, `blocked` and `limited`. These counters apply to the navigation instance.

Movement follows a single ground height per X/Z coordinate. Speed is measured in horizontal meters per second. Routes can detour around a hill or cross a shallow one. They do not plan climbs, jumps, stacked floors, underpasses or mutual crowd avoidance. Complex layouts can exhaust the search, and a returned route may be longer than the shortest possible route.

Run `godot --headless --script tests/nav_tiles_test.gd` from the project directory for both English examples, save and resume, rotated doors, slope checks against independent triangle samples, cache eviction and large detours.
