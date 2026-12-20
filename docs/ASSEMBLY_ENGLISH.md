# Build a custom asset from named parts

In **English**, describe the object once, then refer to a part by name to revise it. Copy the design onto other objects, change a collection together or keep selected pieces exactly as they are. These instructions work offline. Each example below uses the same saved world as the preceding one.

## Make a tabletop model

Open a blank project. Paste the entire block into **English**, then **Preview** and **Apply**. **Brief** accepts the same instructions as separate sentences. Put at least one permanent part in the proposal that creates the design.

```text
Create a design named Orbit sized (2, 2, 2) at (-6, 0) with seed 3 and lagoon palette.
Add a trim box named Stand to Orbit at (0, 0, 0) sized (1, 0.2, 1) with bevel 0.04.
Add a body rod named Stem to Orbit from (0, 0, 0) to (0, 1.6, 0) with radius 0.10 and tip 0.05.
Add a dark ball named Base to Orbit at (0, 0.28, 0) sized (0.8, 0.5, 0.8) rotated (0, 15, 0) relative to Stand varying 10 percent.
Add an accent ring named Rim to Orbit at (0, 0.7, 0) around y with radius 0.65 and tube 0.04 relative to Stem.
Add a light ball named Dots to Orbit at (0.65, 0, 0) sized (0.14, 0.14, 0.14) relative to Rim near only repeat 6 times around y at (0, 0, 0).
Add an accent box named Keys to Orbit at (-0.24, 0.09, 0.39) sized (0.10, 0.08, 0.10) mid and near repeat 3 times by (0.24, 0, 0).
```

The pair `(-6, 0)` places the object in the world on the X/Z plane. The first triple `(2, 2, 2)` sets the final width, height and depth in meters. Grove fits the complete design to that box. Editing the outer bounds of a part can therefore change how much room other parts occupy.

All part positions and lengths use local design units. Positive Y points up. Box and ball positions are centers and their three sizes are full dimensions. Rods run between endpoints and can taper to a smaller tip. Rings turn around X, Y or Z. The tube radius must be smaller than the ring radius.

## Revise one object

```text
Rename part Stand of Orbit to Plinth.
Resize part Plinth of Orbit to (1.2, 0.2, 1.2).
Move part Stem of Orbit by (0, 0.12, 0).
Rotate part Base of Orbit by (0, 30, 0).
Set the channel of part Rim of Orbit to light.
Set the light color of Orbit to #ffe79a.
```

Renaming Stand updates Base’s anchor. Moving Stem shifts both endpoints together. Rim follows Stem, and its repeated Dots follow Rim. The six dots share one part instruction. The object still has one ID and a single fitted box collider.

With a single object selected, replace `Orbit` with `it`. To resolve ambiguous names, use a path such as `props.orbit`. Quote display names containing placement words or connectors.

| Example | Meaning |
| --- | --- |
| `Move part Base of Orbit to (0, 0.35, 0).` | Set the center relative to its anchor or to the design origin. Use **by** to add an offset. |
| `Set the end of part Stem of Orbit to (0, 2, 0).` | Adjust one rod endpoint. **start** changes the other. |
| `Set the tip of part Stem of Orbit to 0.06.` | Set the end radius. **radius** changes the starting radius. Clear the tip for a straight cylinder. |
| `Set the tube of part Rim of Orbit to 0.06.` | Adjust ring thickness. **radius** sets the distance to the tube center. **axis** sets the normal. |
| `Set the bevel of part Plinth of Orbit to 0.02.` | Bevel a box at near detail. |
| `Rotate part Base of Orbit to (0, 30, 5).` | Set box or ball angles in degrees. **by** adds angles to the current setting. |
| `Set the anchor of part Base of Orbit to Stem.` | Measure offsets from the first instance of an earlier part. A rod anchor uses its midpoint. Local coordinates keep their numeric values. |
| `Repeat part Keys of Orbit 4 times by (0.18, 0, 0).` | Replace the repetition pattern. The specified count includes the original. |
| `Repeat part Dots of Orbit 8 times around y at (0, 0, 0).` | Space eight instances evenly around an axis through a local pivot. |
| `Set the detail of part Dots of Orbit to mid and near.` | Choose **near only**, **mid and near** or **all**. At least one part must remain at every distance. |
| `Set the variation of part Base of Orbit to 20 percent.` | Vary the size using the asset seed and part name. Repeated instances share one variation. |
| `Clear the repetition of part Keys of Orbit.` | Keep one instance. Also clear an **anchor**, **rotation**, **bevel**, **tip**, **variation** or **detail** override this way. |
| `Replace part Keys of Orbit with a trim ball at (0, 0.2, 0.4) sized (0.15, 0.15, 0.15).` | Replace the whole definition at the same position in the parts list. Repeat any options you want to keep. |
| `Remove part Keys from Orbit.` | Remove the named part. Reattach or remove its dependents first. |

## Create a collection

```text
Create 12 copies of Orbit named Moons at (0, 0) in 4 columns spaced 3 meters with seed 8.
Lock the design of Moons 2.
Set the channel of part Plinth of the Moons collection to dark.
Give the Moons collection the dune palette.
Set the trim color of Moons 4 to #124578.
Set the LOD distances of the Moons collection to 7 and 24 meters.
```

Moons 1 through Moons 12 are independent objects, starting with seeds 8 through 19. Moons 2 retains its original design and viewing distances. Each other member gets the new part channel, palette and distances. Adjust a single detail by addressing `Moons 4` or `props.moons_4` directly.

For a standalone copy, use `Create a copy of Orbit named Solo at (-2, 4).` Copies start unlocked. They inherit the part list, size, tint, palette and detail settings. A separate material finish, transform, interactions and game rules stay on the source. A seed only changes geometry on parts marked with **varying**.

## Refresh an existing set

```text
Set the radius of part Rim of Orbit to 0.72.
Copy the design of Orbit to the Moons collection.
```

The second line explicitly replaces the design title and **entire parts list** on unlocked members, including the earlier Plinth channel change. Each retains its own palette, custom colors, seed, size, viewing distances and placement. For a smaller revision, address the part on the collection directly. If an unlocked member lacks that part, the whole proposal fails.

To give an existing solid prop the new shape, try the following. This console keeps its ID and goal. Portals, pickups, bridges and buildings have specialized collision and cannot receive a custom design.

```text
Add a console named Switch at (-4, 2).
Add a goal named Listen: use Switch.
Copy the design of Orbit to Switch.
```

## Working limits

- A design holds 1–64 distinct part names, each 1–40 characters. Names are case insensitive. Anchors always point backward in the list, which prevents cycles.
- Repeat a part 2–32 times. The full design may contain up to 256 expanded solids and 8,192 triangles at near detail. Use a nonzero step for a linear pattern.
- Local coordinates range from −64 to 64. Sizes and radii range from 0.001 to 64. Final dimensions range from 0.1 to 12 meters per axis before object scale. Variation accepts 1–45 whole percent.
- Create up to 64 copies per line. Spacing checks cover the new grid. Inspect clearance against existing scenery, spawn points and other grids. Larger designs can require additional spacing.
- Editing a collection or copying designs between objects requires the full editor. [Focused editing](FOCUSED_EDITING.md) supports local changes to one selected asset. A design lock blocks changes to its recipe. Unlock with `Unlock the design of Moons 2.`
- [Palette, seed and detail commands](ATELIER_ENGLISH.md) apply to custom designs. Use one of **body**, **trim**, **accent**, **dark** and **light** for each part.
- Assemblies are static solids. Their parts share the object’s collision, gameplay interaction and transform. By default one box fills openings. Ask for [fitted collision](FITTED.md) to keep them open and [material assignments](COATING_ENGLISH.md) to vary the finish across the same object.

Run `godot --headless --fixed-fps 60 --script tests/assembly_english_test.gd` from the project root to verify creation, revisions, duplication, reference preservation, lock handling and rejection of invalid proposals.
