# Routes between floors

## Give the actor destinations

In a blank project, preview and apply this request in **English**.

```text
Build a five-story lodge building named Ray at (0, 0).
Add an actor named Ari at (0, 0).
Place Ari on Ray 1.
Have Ari patrol Ray 3 then Ray 5 then (1, 2) at elevation 4 then Ray 1.
Set the walking speed of Ari to 3.
Start in Main at (-4, 5).
```

Ari chooses a path from the lower room to the third floor, then to the fifth. The next destination is a specific point in the second room. The first and fifth rooms share horizontal coordinates. Their heights distinguish them in the route search.

In **Project → Game checks**, add the following line and run it.

```text
Check Ari's patrol.
```

Try `Remove the front door from Ray 5.` and repeat the check. The top room has lost its only entrance. Choose **Undo** to restore access. To relocate the destination after moving a building, issue the patrol request again. Grove resolves place names to positions when the request is applied.

## How it works

A location consists of zone, X, Z and absolute elevation in meters. A route is a sequence of walkable segments. A portal step transfers the actor from its entrance to its separately checked arrival. The solver uses the navigation records kept for unloaded regions, so actors can plan a return trip before the region is rendered.

- The first multilevel query builds a spatial index of floors and roofs in eight-meter bins. The terrain is a separate support. Ramps and stairs share the inclined collision plane used by the player.
- An edge midpoint is a candidate join when a second surface supports the same point at the same height. Ground approaches to slopes include room to turn clear of railings. Start points can be anywhere on supported surfaces, including partway up a ramp.
- Search considers straight segments inside each convex surface. It checks walls, guardrails, obstacles, terrain penetration and headroom along the entire segment. It can try obstacle corners when the direct path is blocked. Curved terrain is followed by splitting the walk at the edges of its collision triangles.
- In worlds without portals, the search uses straight-line distance to guide the next expansion. Portal transfers can shorten a journey, so the search uses a zero heuristic when a usable portal pair is indexed. A closed gate is excluded when planning.
- Up to 128 recent requests can be reused per navigation instance. Conditional portals disable that cache because world state can change which passages are open. The graph and cached routes are rebuilt on setup. The save retains the actor's location and activity.

## Designing reliable connections

Align the surface edges and heights. Aim a bridge or slope at the center of an opening. Give a turn a clear landing and leave room for the actor at each end. Keep solids out of the destinations, including the exact center of a named room. Check the return path too.

The solver uses authored walkable surfaces and a bounded search. A lateral overlap that misses both edge midpoints, a complex maze of closely spaced props or a terrain detour around a steep cliff may have a walkable path that this search cannot find. Try moving the connection, widening the landing, removing a blocking prop or adding an intermediate destination. The search budgets are 2,048 expanded sites, 8,192 attempted connections and 16,000 segment sweeps per route, with up to 32 local detour expansions per connection. `nav.floors.stats()` reports limits, cache hits and blocked searches.

A successful plan establishes a geometric route for one pedestrian. It cannot guarantee that the player will stand clear or that an entire crowd will move collision-free. Ground-only actors retain the terrain routing behavior. To include a ground-level actor in multilevel routing on a flat site, set its elevation to zero.

## Reproduce the geometry tests

```sh
godot --headless --fixed-fps 60 --script tests/travel_solver_test.gd
```

The suite independently samples support no farther than 23 horizontal centimeters apart. It checks the climb and descent of a twelve-story tower, a mid-stair start, rotated access, a roof obstacle, changed gates, an airborne portal arrival, a missing section, a ten-centimeter gap, an underpass, and a trip across a triangulated hill. The route check uses analytic collision tests. Full game simulations separately exercise movement and save behavior.
