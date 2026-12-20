# Clearance on multilevel routes

Try this in a blank project. The ramp climbs north from ground level to a landing 4 m above it.

```text
Enable simulation.
Enable navigation.
Set clearance to 0.45 meters.
Build a 2 by 8 ramp named Approach in Main at (0, 0) from elevation 0 to 4 facing north.
Build a 6 by 8 deck named Landing in Main at (0, -8) at elevation 4.
Add an actor named Ari at (0, 6).
Set the elevation of Ari to 0.
Have Ari patrol Landing then (0, 6) at elevation 0.
```

Use `Show Ari's patrol.` to inspect the route. Run `Check Ari's patrol.` to rehearse it. In this example the check covers three legs over 44.83 m, including the return to the first stop.

Now try `Set clearance to 1 meter.` and repeat the check. The first leg is blocked. Both rails take 0.12 m from the 2 m ramp, leaving 1.76 m between them. A 1 m margin on each side needs more than 2 m. Restore `Set clearance to 0.45 meters.` and the check passes again. Clearance is a **project-wide** setting from 0.4 to 1.5 m. Widening the passage is another way to give actors enough room.

## Diagnosing a blocked leg

- Check the actor and stop heights. Explicit elevation zero selects the multilevel solver and means 0 m in world coordinates. A coordinate with no height follows terrain. A named surface supplies its height when the command is applied.
- Match the top and bottom edges of ramps to walkable surfaces. Leave a straight approach between the rail ends. A path across a side rail is blocked even when the two surfaces meet.
- Keep at least 1.745 m above the walker's feet, including the 5 mm allowance. A deck's underside is 0.18 m below the walking surface. Door headers and portal lintels can reduce headroom further.
- A conditional portal checks game state. The closed gate blocks the opening, and both posts remain solid when it opens. Check whether the route is being tested before the condition is met.

## Coverage and limits

`runtime/floor_clearance.gd` checks obstacles for each continuous route segment. The route solver separately checks for walkable support. The clearance index uses compact world records, so testing a distant route does not require loading rendered rooms or running scene physics. It visits the 8 × 4 × 8 m bins crossed by the feet and compares horizontal and vertical overlap at the same point along the segment. This distinguishes a path under a bridge from one across the deck.

Stairs use an inclined collision surface. Terrain is tested along the centerline at triangle boundaries. Walkable slabs use their actual footprint so an expanded edge cannot seal a ramp connection. The extra margin around a supporting wall tapers at its top. This approximation can allow a shoulder to brush an overhang near an edge. Fitted props use conservative projections up to the highest head position over the segment, which can reject tight openings on inclines. Ordinary mesh props use their bounds.

The test uses a shared walking height across rigs. It does not model moving crowds, carried items or individual animation poses. For coverage of rotated walls, slopes, openings, gates and spatial indexing, run `godot --headless --script tests/travel_clearance_test.gd` from the project root.
