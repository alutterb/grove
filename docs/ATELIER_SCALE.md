# Can a collection survive a bulk revision?

Grove's asset trial uses a single blank, partitioned world. It asks Studio’s offline English compiler for 24 collections, each with 64 props. The 1,536 placements represent 384 designs used four times each. The trial exercises geometry, persistence and the cost of a change. A reviewer still has to judge whether the objects belong together, look convincing at normal viewing distances and suit the intended game.

## Try the first collection

In a spare blank project, enter the following in English and preview the result. These commands use the same origin, spacing and seed as the trial.

```text
Enable streaming.
Set world extent to 96 meters.
Start in Main at (-80, -56).
Enable world partitioning.
Set partition size to 8 meters.
Cache 4 world pages.
Create 64 radios named Echo in 8 columns at (-72, -48) spaced 3 meters apart with seed 0 and lagoon palette.
```

For the next revision, keep one design fixed. Starting the sequence at 800 preserves the four base silhouettes in the same order.

```text
Lock the design of Echo 2.
Give the Echo collection the dune palette.
Set the seed of the Echo collection to 800.
```

Echo 1 now uses seed 800. Echo 2 keeps seed 1 and the lagoon palette. Echo 3 uses seed 802. Selecting Echo 3 and entering `Give it the orchid palette.` changes only that prop.

## Reproduce the full measurement

Run from the project directory using Godot 4.8. The [probe](measurements/atelier_scale.gd) works in a new temporary folder and checks the active project's world file before and after. Its final line starts with `ATELIER_SCALE` and contains a JSON object with the tested commands, measurements, fingerprints and failures.

```sh
godot --headless --fixed-fps 60 --script docs/measurements/atelier_scale.gd
```

| Measurement | Interpretation |
| --- | --- |
| Distinct geometry | Each of the three families has four base forms. For seeds 0 through 127, the trial fingerprints the high-detail triangle positions, excluding color, names and recipe metadata. A changed vertex or triangle order can produce a new fingerprint. A numeric difference does not establish a visibly different silhouette. |
| Detail cost | `triangles` sums one copy of each of the 384 designs at near, medium and far detail. `total_triangles` charges the near count for all four copies. The trial sets a budget one triangle below that total and expects an overrun of exactly one. |
| Mesh validity | Each level must fit its declared dimensions, have a base on the floor, contain fewer triangles than the previous level and agree with its budget. The probe checks every triangle for degeneracy and checks finite positions, unit normals, texture coordinates and tangents. |
| Shared meshes | One reference model stays alive as three matching props are created and freed in sequence. All 3,456 duplicate mesh requests across three detail levels must reuse the reference resources. This measures simultaneous reuse with a warm cache. |
| Reopening | All 1,152 measured meshes are rebuilt from reopened recipes. The trial compares the ordered triangle hashes to the initial run. It also checks the full saved world, undo, redo and the edited world after reopening. |
| Revision scope | Nine of the 216 payload pages hold the Echo collection. Restyling 63 unlocked members should preserve the other 207. Editing one selected object should preserve 215. These counts exclude the manifest and indexes. |
| Timing | Milliseconds are local elapsed times for the named phases. Geometry checks include array reads, hashing and validation. Regeneration covers a separate pass after reopening. |

This trial uses headless Godot. It does not draw 1,536 objects at once, measure peak device memory, verify gameplay through the grid, evaluate texture seams or certify hardware performance. The test checks geometric variation within 12 authored base forms. Arbitrary new categories and art direction still need separate evaluation.
