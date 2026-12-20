# Resident travel between floors

To watch a resident climb, paste these lines into a blank project and start the player clear of the staircase.

```text
Build a five-story lodge building named Ray at (0, 0).
Add an actor named Ari at (0, 0).
Place Ari on Ray 1.
Have Ari patrol Ray 3 then Ray 5 then Ray 1.
Set the walking speed of Ari to 3.
Start in Main at (-3, 2).
```

All three stops share a horizontal position. Ari must climb to each floor to arrive. Try saving halfway up and loading again. Ari should resume from the same spot and take a short break at each stop.

## Changing plans

Try these instructions separately after creating Ari.

```text
Schedule Ari at 08:00 to Ray 3 for Display.
Schedule Ari at 17:00 to Ray 1 for Repair.
```

A daily schedule takes precedence over patrol, including across midnight. Conditional goals can override a schedule. An active reaction takes priority over both. A change of destination during a climb triggers a new route from the current position. Patrols stay in one zone. For another zone, use a schedule, reaction or goal and provide a reachable portal with a supported landing.

Named surfaces resolve to coordinates and height when you edit. Reissue the placement or route if you move a destination. An unmarked coordinate such as `(1, 2)` follows terrain. An explicit `(1, 2) at elevation 0` means zero metres in world space, even on a hillside. Use named ramps to sample a slope at the desired coordinates.

## Movement and saves

- An explicit elevation anywhere in a resident's start, patrol, schedule, reaction or goals enables multilevel routing for that resident. Existing ground-only residents retain their original routing and save format.
- Speed uses distance along the surface, including vertical travel. Portal jumps add no walking distance. A resident waits for the player to clear the path or landing when their bodies overlap in height. The player can pass on another floor.
- A closed gate invalidates a route that still needs it. If no route is available, the resident waits and retries. Check support at both ends, headroom, railings, connecting slopes and portal conditions when a trip stalls.
- Saves preserve the current zone, position, elevation, activity, reaction state, patrol index, pause and pending time. Routes are rebuilt after loading. The loader checks support for multilevel residents, including intermediate heights on slopes.
- An approved save migration can upgrade a ground-only resident using terrain height at their saved position. Removing the last explicit elevation from an existing multilevel resident prevents automatic migration. Keep a compatible project copy for old saves.

## Limits and regression test

Simulation allows eight new multilevel route searches within the shared 64-search budget per tick. Deferred requests take turns. Far updates handle up to 512 residents per tick. Each update processes at most 128 segments with up to ten seconds of pending movement. These limits bound work and can delay movement under heavy load. Residents do not coordinate crowd avoidance with each other.

Run `godot --headless --fixed-fps 60 --script tests/travel_sim_test.gd` from the project directory to check movement, player separation, gates, saves, upgrades and scheduling.
