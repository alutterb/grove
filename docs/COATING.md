# Give different parts of a design their own materials

Try a travel case with enamel panels, steel fittings and a leather handle on a concrete stand. The same instructions work on a prop for a shop, a puzzle or a flight simulator. No material changes the object's behavior.

In an empty project, paste the whole block in **English** or **Brief**. Preview the result before applying it.

```text
Create a design named Voyage sized (1.55, 1.17, 0.73) at (-2, 3).
Add a dark box named Stand to Voyage at (0, 0.08, 0) sized (1.55, 0.16, 0.73) with bevel 0.035.
Add a body box named Shell to Voyage at (0, 0.55, 0) sized (1.33, 0.78, 0.55) with bevel 0.083.
Add a trim box named Bands to Voyage at (-0.42, 0.55, 0) sized (0.084, 0.803, 0.577) with bevel 0.024 repeat 2 times by (0.84, 0, 0).
Add a trim box named Latch to Voyage at (0, 0.84, 0.282) sized (0.17, 0.144, 0.045) with bevel 0.014.
Add a trim rod named Pegs to Voyage from (-0.196, 0.93, 0) to (-0.196, 1.11, 0) with radius 0.035 repeat 2 times by (0.392, 0, 0).
Add a body box named Handle to Voyage at (0, 1.101, 0) sized (0.48, 0.107, 0.106) with bevel 0.035.
Apply jade enamel material to Voyage with seed 58 and resolution 256.
Apply steel material to the trim of Voyage with tiles 3.
Apply leather material to part Handle of Voyage with tiles 4 and rotation 90 degrees.
Apply concrete material to part Stand of Voyage with relief 0.7.
```

The handle and shell share the body color channel. The handle's own material takes priority. The bands, latch and pegs share the trim material. To give the latch a different polish while preserving its steel pattern, apply the next line.

```text
Set the material roughness of part Latch of Voyage to 0.17.
```

The latch now has a local copy of the steel recipe. Future trim edits leave that copy alone. To restore inheritance, use `Clear the material from part Latch of Voyage.` To return the entire design to its palette, use `Clear all materials from Voyage.`

## Scope

The most specific assignment wins, in this order.

1. A named part covers every repetition of that part.
2. A channel covers all parts assigned to `body`, `trim`, `accent`, `dark` or `light`.
3. A whole object covers any remaining parts.
4. Unassigned areas keep their ordinary palette colors.

Custom designs accept up to 16 assignments per object. Applying one shared coating over a whole multicolored object hides those palette colors. A material uses its own pigment and receives no additional vertex tint. Clearing the assignment reveals the next applicable material or the original color. Choose **one** material assignment per target. A second assignment replaces the first.

A generated cabinet, radio or plant accepts a whole-object material. Part and channel targeting require a custom design. To try a batch in a fresh project, run the following lines together.

```text
Create 4 radios named Echo in 2 columns at (-3, -3) spaced 3 meters apart with seed 8.
Lock the design of Echo 2.
Apply brushed steel material to the Echo collection with resolution 128.
```

The locked radio keeps its original colors. A collection edit requires full editing. Use `all generated assets` to address every eligible generated object. A legacy [finish](FINISH.md) must be cleared before adding these materials.

## Material vocabulary

| Pattern | Appearance and response |
| --- | --- |
| `steel` | Directional mill streaks, shallow scratches, dark pits and patches of less reflective oxide |
| `enamel` | Smooth glaze with fine crackle and chipped spots that expose a metallic rim and darker undercoat |
| `leather` | Irregular pressed grain, wrinkles and pores with a softer sheen on raised areas |
| `concrete` | Mottled cement, air holes and scattered pale aggregate |
| `copper`, `brass`, `marble`, `slate`, `ceramic`, `oak`, `linen`, `basalt` | The same underlying recipes as the eight original [finishes](FINISH.md) |

Choose an optional quality and tint before the pattern, as in `Apply satin coral enamel material to Voyage.` These words set normal recipe parameters. For example, `satin` sets roughness to 0.43, replacing the procedural variation in that channel. A tint changes the pigment while preserving patterned wear. Use `#227466` or one of the [color names](FINISH.md).

| Setting | Allowed values | Example |
| --- | --- | --- |
| Seed | Whole number from 0 to 65535, default 41 | `Set the material seed of Voyage to 8.` |
| Resolution | 64, 128, 256 or 512 pixels per side, default 128 | `Set the material resolution of Voyage to 512 pixels.` |
| Tiles | 0.1 to 16, default 1 | `Set the material tiles of part Handle of Voyage to 6.` |
| Rotation | −360 to 360 degrees, default 0 | `Set the material rotation of part Handle of Voyage to 45 degrees.` |
| Relief | 0 to 2, default 1 | `Set the material relief of part Stand of Voyage to 0.5.` |
| Tint | Color name or six-digit hex | `Set the material tint of Voyage to #b83d31.` |
| Roughness | 0 to 1, from smooth to rough | `Set the material roughness of Voyage to 0.28.` |
| Metallic | 0 to 1, from nonmetal to metal | `Set the material metallic of the trim of Voyage to 0.9.` |

Use `Set the material roughness of Voyage to default.` to remove a local override. To discard a whole local recipe and follow the parent again, clear the material on that target.

## Maps, imports and limits

Each generated material repeats across both image axes. Grove samples a continuous noise field and wraps neighboring height samples to make its normal and occlusion maps. The UVs use local planar coordinates, with one repeat per meter before the object's overall scale. Changes to tiles or rotation transform the UVs. Chart boundaries and low-detail geometry can still show seams. Chipping is an image pattern and does not detect mesh edges. Relief affects shading and leaves geometry and collision unchanged.

| Map | Encoding |
| --- | --- |
| Albedo | RGB color in sRGB |
| Normal | Tangent-space RGB, positive Y, linear data |
| ORM | Red stores ambient occlusion, green stores roughness and blue stores metallic, all as linear data |

Use matching square images for a custom material, in the same sizes as the recipes. Include a 1–160 character source and usage credit. Only tiles, rotation and relief can be adjusted after import. To change the actual image data, replace the source maps. The credit is a record supplied by the creator and cannot establish ownership.

The saved representation holds three base64 PNGs. The decoder expects 8-bit RGB or RGBA with standard filtering and no interlacing. It accepts an optional sRGB intent, checks dimensions and chunk integrity, rejects embedded profiles and comments, and discards alpha. Imported maps may have seams if their edges do not already match. Three embedded images per assignment can grow the project quickly, especially when copied across objects. Prefer procedural recipes for large batches.

The three generated maps occupy nine bytes per pixel before mipmaps. A set at 512 pixels uses 2.25 MiB of raw image data, sixteen times as much as one at 128. The shared cache retains at most 1,048,576 pixels across all map sets. Live materials can retain more data. CPU synthesis is synchronous on a cache miss. Use small maps for iteration and reserve 512 for close-ups. The previous whole-object finish controls still stop at 256.

## Reproduce the checks

From the project folder, run `godot --headless --fixed-fps 60 --script tests/coating_test.gd`. The test compares all eight established patterns to the previous channel data, inspects the four new recipes, checks exact edge continuity, validates imported maps and verifies texture sharing, mipmaps and eviction. These checks measure map behavior and integrity. Review the result in your own scene under its actual lighting.
