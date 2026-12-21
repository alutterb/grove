# Generate and revise a collection in English

A collection is a named set of individually editable objects. Each object keeps its own design, stable ID, collision and placement. You can use the same collection in a gallery, a puzzle or a simulation. Game rules are separate.

## Build a first set

In the full editor, paste these three lines into **English**, select **Preview**, inspect the changes, then choose **Apply**. The same lines work as separate sentences in **Brief**. These patterns run offline.

```text
Create 12 radios named Echo in 4 columns at (-5, -4) spaced 2 meters apart with seed 40 and lagoon palette.
Create a cabinet named Linden at (-2, 3) with dune palette.
Create a potted plant named Fern at (2, 3) with seed 3 and forest palette.
```

Echo 1 starts at (−5, −4). Each row fills from left to right along positive X. The next row starts two meters farther along positive Z. Echo 12 ends at (1, 0). The Echo collection uses seeds 40 through 51. Linden and Fern are separate objects.

Try these edits together and inspect the proposed differences.

```text
Give Echo 2 the ember palette.
Set the asset seed of Echo 2 to 99.
Lock the design of Echo 2.
Give the Echo collection the dune palette.
Set the seed of the Echo collection to 8.
Set the trim color of the Echo collection to #b52d44.
Set the LOD distances of the Echo collection to 6 and 20 meters.
```

Echo 2 keeps its ember design, seed 99 and original viewing distances. Echo 3 gets seed 10. A locked or deleted member keeps its slot from being reassigned during a collection edit. Renaming Echo 3 leaves its slot intact too.

## Choose the object and its shape

Use `radio`, `cabinet` or `potted plant` for one object, and `radios`, `cabinets` or `plants` for a set. The seed selects one of four forms in a cycle. Add four to keep the form while requesting another variation. Two seeds can produce visually similar results.

| Family | Seeds 0, 4, 8… | Seeds 1, 5, 9… | Seeds 2, 6, 10… | Seeds 3, 7, 11… |
| --- | --- | --- | --- | --- |
| Radios | Stereo portable | Shortwave receiver | Wave monitor | Cathedral radio |
| Cabinets | Sunburst armoire | Card catalogue | Travelling trunk | Book cabinet |
| Potted plants | Sunburst | Lotus | Orchid | Palm |

| Instruction | Effect |
| --- | --- |
| `Create a cabinet named Keepsake in Main at (4, 3).` | Create a single object in a named zone. Without a zone, Grove uses the current one. |
| `Create four radios named Dash in 2 columns at (5, -4).` | Start a second collection. Counts can be spelled out up to twelve. |
| `Unlock the design of Echo 2.` | Permit explicit design changes. |
| `Make Echo 2 a potted plant.` | Replace its shape. Keep the ID, placement, collection, seed, palette and linked game rules. |
| `Set the asset seed of it to 1.` | Revise the selected design. You can also use the exact ID, such as `props.echo_2`. |
| `Resize Echo 2 to 1 by 1.2 by 0.5 meters.` | Set width, height and depth. A later seed or shape change keeps nondefault dimensions. |
| `Give all generated assets the forest palette.` | Change all unlocked assets from these three families, including individual objects across zones. Ordinary props keep their designs. |
| `Give all generated assets LOD distances of 5 and 15 meters.` | Change the two display thresholds across unlocked generated assets. |

Any ordinary solid prop can receive one of these shapes. For example, `Make Click a radio.` keeps an existing console named Click connected to its goal. Pickups, portals, bridges and buildings use specialized collision and cannot receive these meshes. Replacing an imported mesh removes its embedded geometry and source receipt from that prop. Keep the original file.

## Direct the colors

Choose `lagoon`, `ember`, `dune`, `orchid`, `glacier` or `forest`. Each palette has five independently editable colors. Use one per line, with a basic color name or a six-digit hex value.

```text
Set the body color of Linden to #803545.
Set the trim color of Linden to #965439.
Set the accent color of Linden to gold.
Set the dark color of Linden to #152c39.
Set the light color of Linden to #fff0c9.
```

`Reset the body color of Linden.` restores one palette color. Choosing a named palette clears every custom color on the targeted assets. Changing seed or family keeps custom colors. The generic whole-object tint and [surface finish](FINISH.md) can obscure these colors. New assets start with a white tint.

## Scope and limits

- Each collection member has its own ID.
- Defaults are seed 0, lagoon, 2.5 meters between centers, enough columns for a roughly square grid, and [distance detail](LOD.md) thresholds at 10 and 30 meters. Without coordinates, Grove chooses the first available grid point for the anchor.
- Spacing sets the distance between centers. Grove keeps overlaps.
- The seed increases by one per slot. A world-wide seed change instead numbers every generated asset in sorted object-ID order, skipping locked designs while reserving their place in that order.
- A design lock protects the recipe. The object can still move or be removed. Portable material and collision assignments are part of its protected recipe. Use full editing for collections and project-wide changes. [Focused editing](FOCUSED_EDITING.md) handles one object at a time.

Run `godot --headless --fixed-fps 60 --script tests/atelier_english_test.gd` to check example syntax, group and selection scope, locks, identity, size overrides and invalid requests in private worlds.
