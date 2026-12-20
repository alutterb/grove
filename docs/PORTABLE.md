# Grove 05M · Portable materials and fitted collision

Use this workflow for static designs in any genre. The examples share one engine. They add nothing to your starter scene until you apply a proposal. No hosted model, paid account or external renderer is required.

## Start with a finished example

1. Open the project in Godot 4.8. In **Grove** choose full editing and **English**.
2. Enter `Import designs from Studio.zip.` Review the six additions and apply. They arrive as editable designs in the current zone. Existing IDs are protected. Choose **Undo** to remove the import in one step.
3. Enter `Show collision of Arcade.` Compare the physical surface with the finished model. Walk through the center in Play.
4. In English, preview `Apply leather material to the trim of Arcade with seed 18 and tiles 3.` The inlays keep their own assignment. Undo restores the original enamel.
5. Try `Use box collision for Arcade.` The opening becomes solid. Restore `Use fitted collision for Arcade at near detail.` to walk through again.

The [offline tracker](Grove-Progress.html#surfaces) includes a movable before-and-after divider, close-ups, measured collision geometry, an English command builder and a [recorded walk](measurements/05M-walk.webm). The [standalone game pack](measurements/05M-Arcade.pck) contains a separate scene with a spawn facing the gateway. Run `godot --main-pack docs/measurements/05M-Arcade.pck` from the project folder.

| Object | Material choice | Physical choice |
| --- | --- | --- |
| Arcade | Concrete piers, marble flutes, brass accents and original Filigree inlays | Near detail with a clear span of 2.70 m and 3.15 m overhead |
| Lens | Dark steel, teal and orange enamel | Mid detail |
| Lyra | Wood, metallic trim and a leather foot | Near detail |
| Haven | Glazed ceramic, oak and copper | Mid detail |
| Orbit | Oak base, steel blades and brass trim | Near detail with the blades excluded |
| Tide | Linen, leather and brass | Far detail with the propeller excluded |

Arcade was built using [45 named parts in English](measurements/arcade.txt). The other designs use [additional material and physics instructions](measurements/finishes.txt). Try the [42 commands from the tracker](measurements/05M-commands.txt) individually on a fresh import. Some commands deliberately reverse earlier ones.

## Bring in three artist-authored maps

Put a material folder directly in `imports`. Use a short name with letters, digits, hyphens or underscores. Use regular files. The included [Filigree folder](../imports/Filigree) shows the naming and format. The [source generator](measurements/filigree.gd) recreates this example procedurally.

| Name | Meaning |
| --- | --- |
| `albedo.png` | Surface color, sRGB |
| `normal.png` | Tangent-space, positive Y, linear channels |
| `orm.png` | Red for ambient occlusion, green for roughness, blue for metallic, all linear |
| `credit.txt` | One line with source and basis for reuse, 1–160 characters |

All maps must have the same square size of 64, 128, 256 or 512 pixels. Use non-interlaced 8-bit RGB or RGBA PNGs with ordinary image data and optional sRGB intent. Remove embedded profiles and comments. Grove discards alpha. See [material details](COATING.md) for the exact limits.

Enter `Import material from Filigree onto part Foot of Orbit.` by itself in **English**. Once applied, the saved project contains the normalized pixels and credit. Changing the files on disk leaves existing assignments alone. Import again to replace them. The project can travel independently of the original folder. Adjust the mapped surface in separate or combined English edits.

```text
Set the material tiles of part Foot of Orbit to 2.
Set the material rotation of part Foot of Orbit to 30 degrees.
Set the material relief of part Foot of Orbit to 0.6.
```

An imported map set carries its own color, roughness and metal response. For more controls, apply a generated pattern. [Twelve patterns and their parameters](COATING_ENGLISH.md) are available in English or Brief. [Studio](COATING_STUDIO.md) shows each map, material overrides, lighting, selected geometry and collision. Use one assignment per role where possible. A named part overrides its channel, which overrides the whole design. Each assembly accepts up to 16 material assignments. A legacy whole-object finish must be cleared before these assignments can be applied.

## Transfer a collection

Enter `Export all assets as GLB with all detail levels.` in Studio and choose a new ZIP. Place the intact ZIP under `imports` in the receiving project. Enter `Import designs from MySet.zip.` using its actual filename. Use the same Grove and Godot build. The importer validates the manifest and file list, checks the contents and reproduces the GLBs before proposing any edits. It never unpacks files onto disk. This integrity check does not establish authorship. Share only designs and materials you have a right to redistribute.

The destination keeps the imported IDs, names, design rules, locks, placement, tint, detail settings, material credits and collision configuration. It creates ordinary props in the selected zone or the start zone. Gameplay scripts, objectives and other record references are omitted. For a full scene use project import with [the saved example](measurements/05M-Arcade.json). Review clearances, the spawn and any zone budgets after import. Each command still requires normal preview and validation. Disk imports are restricted to direct English requests in Studio and `tools/direct.gd`. Models cannot supply an arbitrary path. The preview command below leaves the world unchanged.

```sh
godot --headless --script tools/direct.gd -- --text "Import designs from Studio.zip."
```

Standard GLB readers see the surface maps. Fitted physics is a Grove extension stored as node metadata. Grove restores it on ZIP import. See [portable export](PORTABLE_EXPORT.md) for reconstructing a collision shape from the metadata in a separate Godot project. Arbitrary third-party GLBs do not gain editable parts on import.

## Limits to plan for

- [Fitted collision](FITTED.md) follows static triangles. A very small opening can still be narrower than a character capsule. Navigation uses a conservative footprint and can decline narrow diagonal passages. Use simpler detail or the box for background scenery. Dynamic rigid-body fitting and animation-driven collision are outside this feature.
- Material generation is synchronous. Tile seams, texture scale, authored style and response under different lighting need visual review. Repeated copies share rendering resources. Imported pixels still occupy space in saved records. Keep exports within 256 instances, 16 MiB per model and manifest, and 512 MiB total uncompressed.
- The [scale test](COATING_SCALE.md) covers 384 matched pairs and three geometry levels. It does not measure target-device performance. The large-campaign trial and short-prompt interpretation remain open.

## Repeat the proof

Use a new, empty output directory for the gallery. It rebuilds the six designs from English, applies the map import, writes a game pack and exports and imports the collection. The editor test creates a private workspace. The walk runs the real player with keyboard input.

```sh
mkdir -p /tmp/grove-surface-example
godot --headless --script docs/measurements/portable_gallery.gd -- /tmp/grove-surface-example
godot --headless --fixed-fps 60 --script docs/measurements/transfer_studio.gd
godot --headless --fixed-fps 60 --main-pack "$PWD/docs/measurements/05M-Arcade.pck" --script "$PWD/docs/measurements/arcade_walk.gd"
godot --headless --fixed-fps 60 --script docs/measurements/coating_scale.gd
```

See the [gallery](measurements/05M-gallery.json), [Studio](measurements/05M-studio.json), [walk](measurements/05M-walk.json), [Blender readback](measurements/05M-exchange.json) and [scale](measurements/05M-scale.json) reports. The distinct ZIP hashes for rendered and headless builds reflect archive timestamps. The extracted file contents were compared byte for byte.
