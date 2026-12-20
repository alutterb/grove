# Materials in Grove

Select **Brief** in an empty scene and paste this example. Select **Preview**, inspect the props and choose **Apply → Play**. Face the console and press **E**. The vase changes from weathered copper to polished green marble. Use Reset to restore copper. Saving between the switches retains the chosen finish.

```text
Disable combat, inventory, journal and progression.
Enable streaming. Set cell size to 8 meters. Set world extent to 96 meters.
Add a console named Switch at (0, 4). Add a vase named Vessel at (-2, 2).
Finish Vessel with weathered copper.
When listening is true finish Vessel with polished jade marble.
When listening is true set Vessel's UV scale to 2.
Add a console named Reset at (2, 4).
Add a goal named Listen: use Switch. When Listen is complete set listening true.
Add a goal named Mute: use Reset. When Mute is complete set listening false.
```

The same commands work one per line in **English**. After selecting the vase, try `Finish it with brushed brass` or `Rotate its UVs by 30 degrees`. Replace names with `props.vessel` when two records have the same display name.

## Recipes

Use `Finish Vessel with` followed by an optional surface quality, an optional tint and one pattern. The generator uses a controlled vocabulary. All five maps come from the same deterministic recipe and seed.

| Pattern | Visible features |
| --- | --- |
| `copper` | Metallic copper, turquoise patina and small pits |
| `brass` | Fine directional brush strokes and occasional scratches |
| `marble` | Veins, mineral threads and clouds. Dark tints give pale veins |
| `slate` | Dark fractures and terraced cleavage planes |
| `ceramic` | Grouted squares, glazed centers and pooled color at edges |
| `oak` | Wavy fibers and knots |
| `linen` | Raised woven threads |
| `basalt` | Porous stone with glints of mica |

Qualities adjust relief, roughness or metallic response. Choose `aged`, `brushed`, `glazed`, `glossy`, `matte`, `oxidized`, `polished`, `rough`, `satin`, `smooth`, `weathered` or `woven`. Use Grove’s basic colors, a six-digit hex tint such as `#308c7a` or one of `jade`, `ivory`, `cobalt`, `coral`, `indigo`, `walnut`, `charcoal`, `terracotta`, `sage`, `honey`, `celadon` or `sand`.

## Edit one property

| English command | Effect |
| --- | --- |
| `Set Vessel's finish seed to 21` | A variation from 0 to 65535, default 41 |
| `Set Vessel's finish resolution to 256 pixels` | Choose 64, 128 or 256 pixels per side. Default 128 |
| `Set Vessel's finish tint to jade` | Change the body color and retain the pattern |
| `Set Vessel's UV scale to 2` | Repeat 0.1–16 times per UV unit, default 1 |
| `Set Vessel's UV rotation to 35 degrees` | Set an absolute angle from −360 to 360 degrees |
| `Rotate Vessel's UVs by 90 degrees` | Add to the current angle and wrap at a full turn |
| `Use triplanar mapping on Vessel` | Blend three local-space planar projections to soften chart seams and avoid stretched UVs |
| `Use UV mapping on Vessel` | Use the authored geometry’s UVs, the default |
| `Set Vessel's relief to 0.6` | Scale the shading normal from flat at 0 to exaggerated at 2. Default 1. Geometry and collision stay fixed |
| `Set Vessel's roughness to 0.4` | Override procedural roughness with a constant from 0 to 1 |
| `Set Vessel's metallic to 0.7` | Override procedural metallic response with a constant from 0 to 1 |
| `Set Vessel's roughness to default` | Remove this override. The other property commands accept `default` too |
| `Clear Vessel's alternate finish` | Keep the base finish and remove the signal |
| `Clear Vessel's finish` | Remove both PBR recipes and reveal the underlying prop materials |

A new recipe preserves mapping, rotation, repeat, resolution and seed. Other material values come from the new description. **Finish** takes priority over a prop’s original texture, tint and vertex colors on opaque lit surfaces. To select procedural marble, use `Finish Vessel with marble`. The older `Give Vessel a marble finish` still selects the original texture.

Each prop accepts one optional signal. Set its base finish first, then prefix an alternate recipe or an alternate property edit with `When listening is true`. Substitute any flag ID and use `false` for the opposite condition. An absent flag reads as false. The player’s current flags select the material on each mount and after loading a save. Signals never nest.

## Rendering and limits

Grove calculates albedo, tangent-space normals, ambient occlusion, roughness and metallic maps. The shader reads albedo as sRGB and the other channels as linear data. Height differences wrap around each tile edge. The shader computes the tangent frame from the transformed geometry and UVs, including imported geometry without stored tangents. UV rotation or a noninteger repeat can still expose mismatched edges on an authored UV chart. Try triplanar mapping in those cases.

To budget these finishes across a scene, enter `Enable texture streaming.` in full editing. Open **Project → Texture atlas** to see how many objects share each recipe. The [texture guide](TEXTURE_STREAMING.md) covers Zstd pack storage, camera distance, the resolution ceiling and the atlas memory cap. The ceiling applies to base and alternate finishes. Studio’s individual channel previews show the authored source.

With texture streaming off, the runtime shares identical map sets. UV controls and relief change shader parameters without regenerating the maps. The least-recently-used cache holds up to 524,288 base pixels per map channel across all cached sets, equivalent to eight sets at 256 × 256. Active materials can retain evicted resources. Mip levels, driver allocation and live references add cost. First use generates the images synchronously, so use a small family of shared finishes on dense scenes. There is no external texture service, texture atlas or on-disk texture stream in this pipeline.

Run `godot --headless --fixed-fps 60 --script tests/finish_test.gd` to check recipes, map continuity, mip levels, normal vectors, cache limits, local surface edits, game signals, remounting and save restoration.
