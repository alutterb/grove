# Direct materials and collision in English

Give a whole generated object a material, then override one channel or a named part. The same commands work across a collection. Assigning a material changes the visible surface. Fitted collision is a separate choice.

## Try a working example

In a blank project, paste these lines into **English** or **Brief**, select **Preview**, and inspect the proposal before applying it.

```text
Create a design named Orbit sized (2, 2, 2) at (-4, 0).
Add a trim box named Stand to Orbit at (0, 0, 0) sized (1, 0.2, 1) with bevel 0.04.
Add a body rod named Shaft to Orbit from (0, 0, 0) to (0, 1.5, 0) with radius 0.07.
Add a trim ball named Blades to Orbit at (0, 1.4, 0) sized (1, 0.12, 0.48) rotated (0, 35, 0) varying 10 percent.
Add a light ball named Stud to Orbit at (0, 0.15, 0.4) sized (0.12, 0.12, 0.12) near only.
Apply oak material to Orbit with seed 4 and resolution 128 and roughness 0.4 and metallic 0.8 and tiles 2 and rotation 45 and relief 1 and tint #6688cc.
Apply brass material to the trim of Orbit.
Apply steel material to part Blades of Orbit.
Set the material roughness of part Blades of Orbit to 0.3.
Use fitted collision for Orbit at mid detail.
Exclude part Blades from collision on Orbit.
```

**Read the result.** Shaft and Stud inherit the oak base material. Stand gets brass from the trim channel. Blades shares that channel but has its own steel assignment, so it stays steel. Collision uses the middle level of detail. Stud is visible only at close range, and the exclusion removes Blades from the collider.

For an architectural example, open the [Arcade instructions](measurements/arcade.txt) in a separate blank project. The fluted pillars flank a walkable opening. Try `Use box collision for Arcade.` to see how a single solid box changes passage through the doorway. Restore `Use fitted collision for Arcade at near detail.` before playing again.

## Choose a target

| Instruction | Scope |
| --- | --- |
| `Apply enamel material to it.` | Currently selected generated asset. |
| `Apply concrete material to props.orbit.` | Exact object ID, leaving channel and part overrides in place. |
| `Apply slate material to the body of Orbit.` | All parts using that channel unless they have their own material. |
| `Apply copper material to part Blades of Orbit.` | The named part, including its repetitions. |
| `Apply linen material to the trim of the Moons collection.` | Matching channel on every unlocked collection member. |
| `Apply basalt material to all generated assets.` | Base material on unlocked generated objects across the project. |

Whole-object materials work on [preset families](ATELIER_ENGLISH.md) and [custom assemblies](ASSEMBLY_ENGLISH.md). Channel and part assignments require assemblies. Valid channels are **body**, **trim**, **accent**, **dark** and **light**. Each object holds up to 16 assignments. The most specific assignment wins. Unassigned parts use the underlying palette if there is no matching channel or base material.

A legacy [finish](FINISH.md) and these material assignments cannot coexist. Use `Clear the finish of Orbit.` before moving to this system. Use `Clear all materials from Orbit.` before switching back.

## Tune or clear a material

Available patterns are **oak**, **linen**, **copper**, **brass**, **marble**, **slate**, **ceramic**, **basalt**, **steel**, **enamel**, **leather** and **concrete**. Optional qualities and tints can be combined, for example `Apply polished ivory marble material to Orbit.`

| Parameter | Range or choices |
| --- | --- |
| seed | Whole number from 0 to 65535. Independent of the asset’s geometry seed. |
| resolution | 64, 128, 256 or 512 pixels per side. |
| roughness, metallic | 0 to 1. |
| tiles | 0.1 to 16. |
| rotation | −360 to 360 degrees. |
| relief | 0 to 2. Affects shading, leaving geometry and physics unchanged. |
| tint | A basic color, a [finish tint](FINISH.md) or a six-digit hex value. |

Applying a new material replaces the recipe at just that target. Use `Set the material tiles of part Stand of Orbit to 3.` to change one property. When Stand inherits brass, this edit copies the inherited recipe to Stand, then changes its tiling. Other trim parts keep the original.

- `Reset the material tiles of part Stand of Orbit.` restores the default value for that property.
- `Clear the material of part Stand of Orbit.` removes the local recipe so Stand inherits from trim again.
- `Clear the material of Orbit.` removes only the base assignment. Channel and part recipes stay intact.
- `Clear all materials from Orbit.` removes all of the object’s material assignments.

Imported map sets retain their pixel data and attribution. Their **tiles**, **rotation** and **relief** settings can be edited directly. Other changes require replacing the source or applying a new recipe.

## Choose what blocks movement

`Use fitted collision for Orbit.` defaults to near detail. Add **at mid detail** or **at far detail** to use a simpler version. The collider keeps the chosen detail even as the camera moves. Low-detail geometry can omit small parts. Check the passage, clearance and any moving actors in the actual scene.

`Exclude part Blades from collision on Orbit.` removes the named part from the fitted collider while keeping it visible. `Include part Blades in collision on Orbit.` removes the exclusion. A part still needs to exist at the chosen detail level to block movement. Leave at least one part in the collider. `Use box collision for Orbit.` restores the single-box default and clears exclusions.

## Revise a collection safely

After the first example, try these lines together in the full editor.

```text
Create 12 copies of Orbit named Moons at (0, 0) in 4 columns spaced 3 meters with seed 8.
Lock the design of Moons 2.
Apply rough leather material to the trim of the Moons collection with seed 42 and resolution 256.
Set the material relief of part Blades of the Moons collection to 0.55.
Use fitted collision for the Moons collection at far detail.
Include part Blades in collision on the Moons collection.
Set the seed of the Moons collection to 100.
```

The original and Moons 2 retain their settings. The other 11 members get leather trim, revised steel relief and far-detail collision. Each copy keeps its own material settings as its geometry seed changes.

Renaming an assembly part updates its material and exclusion references. Removing a part removes its assignments. Edits that invalidate another member’s references fail as a single proposal. Use full editing for groups. [Focused editing](FOCUSED_EDITING.md) supports one selected asset.

Run `godot --headless --fixed-fps 60 --script tests/coating_english_test.gd` to check the authoring commands and rejection cases in private worlds.
