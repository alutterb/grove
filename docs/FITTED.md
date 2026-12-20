# Make an opening the player can use

A generated object starts with one solid box. That works for a small cabinet. If players should be able to pass through an arch or between the legs of a large object, ask Grove to fit collision to the object's triangles.

## Try a doorway

Open a new project. Paste the following into **English**, preview it and apply. Each line is also a sentence in **Brief**.

```text
Create a design named Threshold sized (2.6, 2.5, 0.5) at (0, 0).
Add a body box named Pier to Threshold at (-1.1, 1.25, 0) sized (0.4, 2.5, 0.5) repeat 2 times by (2.2, 0, 0).
Add an accent box named Lintel to Threshold at (0, 2.3, 0) sized (2.6, 0.4, 0.5).
Add a trim box named Curtain to Threshold at (0, 0.93, 0) sized (1.87, 1.86, 0.09).
Use fitted collision for Threshold at near detail.
Exclude part Curtain from collision on Threshold.
```

Play and walk through the center. The two posts and lintel block movement. The panel stays visible, but the player can pass through it. This example deliberately uses a rigid panel so the physical change is obvious. It is safe to remove the panel from the design if you want an unobstructed view.

Try these as separate edits. Test the change after each one.

| Instruction | Effect |
| --- | --- |
| `Include part Curtain in collision on Threshold.` | The panel blocks the doorway again. |
| `Use fitted collision for Threshold at mid detail.` | Use the middle geometry level for physics. The existing exclusions, if any, still apply. |
| `Use fitted collision for it at far detail.` | Use the selected prop's coarsest geometry. Check the fit on curved surfaces. |
| `Use box collision for Threshold.` | Restore the solid bounding box and clear all exclusions. |

Fitted collision works on [generated families](ATELIER_ENGLISH.md) and custom assemblies. Choose `near`, `mid` or `far`. Omitting the level selects near detail. Only custom assemblies have named parts to exclude. Excluding a repeated part removes every copy of that part from physics. Keep at least one physical part present at the chosen level. A part marked `near only` has no collision at mid or far detail.

## Keep the fit predictable

- **Choose physics detail independently.** The level stays fixed as the camera moves. Visible geometry may simplify at a distance. Check sensitive gaps in Play.
- **Keep the same placement.** Grove fits the chosen geometry to the object's dimensions before removing excluded parts. Decorative exclusions leave the structural parts in place. Yaw and uniform scale apply to the whole object.
- **Use a static surface for openings.** The physics body uses double-sided triangles. It behaves as a hollow surface. Keep player starts and arrivals outside solid parts. This option does not simulate moving parts, rigid-body objects or cloth.
- **Measure the real passage.** The player's capsule is 1.82 m tall with a 0.29 m radius. A visible opening can have a raised sill that catches the feet. A ring's center can admit the capsule while its bottom edge blocks a ground-level crossing.

## How scheduled actors move

When navigation is enabled, a ground actor uses a 1.74 m capsule with 5 mm of extra vertical clearance. Use `Set clearance to 0.5 meters.` to change the horizontal margin. The default is 0.45 m. A passage wide enough for the player can still be too narrow for a scheduled actor, and a low beam can stop the taller player alone.

Grove first checks the oriented bounds of each candidate in the path. On the first intersecting sweep, it projects only the relevant triangles into local ground coordinates. Triangles crossing the actor's head plane are clipped at that height. On uneven terrain Grove raises the plane by the maximum nearby ground rise, or conservatively uses the full height when more than 1,024 terrain vertices would need inspection. This handles overhead beams without requiring a physics scene for an unloaded district.

The projection groups triangle bounds on a 48 by 48 grid, merges neighboring runs, applies the object's orientation and scale, then expands each resulting rectangle by the navigation margin. This approximation can reject a narrow or diagonal gap that a human player could negotiate. It does not enable climbing or walking on top of a prop. Test important routes with their actual scale, rotation and terrain.

## Check cost and behavior

Run `godot --headless --fixed-fps 60 --script tests/fitted_test.gd` from the project root. It tests real player movement and capsule sweeps, head and foot clearance, matching offscreen routes, in-memory sharing and a world with 384 generated props. The printed navigation timings describe one headless process on the machine running the test. They do not predict a rendered frame rate.

The shared caches retain up to 32 triangle arrays, 128 projected layouts and 512 weak references to static collision shapes. Mounted instances keep their own references. Each navigation index retains the local blockers it has resolved until the next world setup. Using a simple box for small background objects avoids this work. The [larger material and collision trial](COATING_SCALE.md) tests repeated assemblies across world revisions.
