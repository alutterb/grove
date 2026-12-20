# Texture streaming in Grove

Use one finish on any number of props. Change one prop through an event, move the camera away, or cross into a new zone. Grove decides which materials to keep near the camera or player. These settings work with a single scene, a model-streamed world or a partitioned world.

## See a shared material change

1. Open the project in Godot 4.8. Choose **Grove → Project → Texture study · Glaze Study**. Review the [English brief](../examples/glaze_study.brief.txt). Applying an example replaces the current project, so export a copy of your design first.
2. Choose **Apply**, then **Play**. The new game starts facing Bloom. The bottle to its left, Echo, shares the same blue ceramic. The live meter shows nine bound props and four active layers after loading.
3. Press **E**. Bloom changes to brushed brass. Echo keeps the original ceramic slot. Four materials become five. Look for 853.3 KiB on the meter. The standalone pack uses the same scene and interaction.

| Before pressing E | After pressing E |
| --- | --- |
| ![Two objects share cobalt ceramic](measurements/05G-blue.webp) | ![Bloom turns to brass and Echo stays blue](measurements/05G-brass.webp) |

The screenshots use the recorded 1 MiB configuration. The example opens at 2 MiB. Both budgets fit these five layers. Play the included game directly from the project folder with `godot --main-pack builds/Glaze-Study.pck`.

## Design in English

Open the [budget calculator](Grove-Progress.html#calculator) in a browser to generate the whole set of commands. Its estimate assumes every tile uses the selected size. Choose **Copy commands** and paste the result into a full editing session.

Full editing accepts one command per line in **English**. **Brief** also accepts several sentences together. Choose **Preview**, inspect the proposed changes, then **Apply** or **Discard**. Undo and redo work for settings. A change to texture storage alone keeps save compatibility. Changes to an object or its behavior follow the normal save rules.

| What you want | Write this | Effect |
| --- | --- | --- |
| Opt in | `Enable texture streaming.` | Creates project settings with the defaults below. |
| Inspect the project | `Show texture atlas.` | Opens the Studio meter without modifying the project. Use this on its own, or choose **Project → Texture atlas**. |
| Budget the atlas | `Set the texture budget to 2 MiB.` | Default 2,048 KiB. Range 16–65,536 whole KiB. |
| Limit resolution | `Set texture resolution to 128 pixels.` | Default 128. Other limits are 32, 64 and 256. A smaller source keeps its original size. |
| Set page width in layers | `Use 4 layers per atlas.` | Default 4. Range 1–16. Pages can be smaller when demand is lower. |
| Control distance | `Stream textures within 40 meters.` | Default 40 m. Range 1–8,192 m in the horizontal plane. |
| Limit new layers | `Upload 2 textures per frame.` | Default 2. Range 1–16. One upload here publishes the pair of images for one material. |
| Compress the pack | `Set texture compression to Zstd.` | Default Zstd. `Use raw textures.` saves uncompressed tiles. |
| Monitor the game | `Show texture stats.` | Displays allocated and allowed KiB, layers, bound props, waiting, uploads, evictions and over-budget count on supported window sizes. `Hide texture stats.` restores the default. |
| Opt out | `Disable texture streaming.` | Removes these settings. Individual finishes still work using the original renderer. |

Any individual setting opts in. When a budget is too low for even one tile at the chosen resolution, raise the budget or lower the resolution first. Specify KiB or MiB for precise values. Decimal kB and MB convert down to whole KiB. Review the numeric result.

For a local model, the project specialist is `atlas`. In **AI team**, try these requests together.

```text
@atlas world: Give the texture budget 1536 KiB.
@atlas world: Use 6 layers per texture atlas.
@atlas world: Stream textures within 25 meters of me.
@atlas world: Allow 3 texture uploads per frame.
@atlas world: Use a texture resolution of 64 pixels.
@atlas world: Use raw textures for storage.
@atlas world: Show the texture monitor during play.
```

[Choose the model](MODELS.md) independently from the surface designer. Each request proposes one command. Review the merged result. The controlled language runs offline without weights. General prose can still be misunderstood by a model.

### Give one object a second state

Here is the interaction in a smaller form. Paste this in **Brief** in an empty project.

```text
Start in Main at (0, 3.6).
Enable texture streaming. Show texture stats.
Add a fluted vase named Bloom at (0, 0).
Set the mesh size of Bloom to (1.45, 2.35, 1.45).
Finish Bloom with glazed cobalt ceramic.
Add a bottle named Echo at (-1.8, -0.55).
Finish Echo with glazed cobalt ceramic.
Add a goal named Fire: use Bloom.
When Fire is complete set fired true.
When fired is true finish Bloom with brushed brass.
```

The objects share pixel data. Their UV scale, projection, rotation and relief can differ. Each object still has its own transform, behavior, fallback material and links. The optional goal supplies a flag. Any existing game rule that sets the same flag can supply the trigger instead.

## Understand the two counts

The meter at the top follows the **current camera** in Studio and the **player** in Play. A slot is one allocated layer in each of two texture arrays. A layer includes its smaller mipmap levels down to 1 × 1. Sharing a recipe saves slots. In contrast, the project list counts all distinct pixel recipes across every zone, including the optional second finish for each prop. Its estimate sums one layer per distinct recipe. The thumbnails are small regenerated samples.

| Resolution | Bytes per pair, all levels | Minimum whole KiB | Pairs within 384 KiB |
| ---: | ---: | ---: | ---: |
| 32 | 10,920 | 11 | 36 |
| 64 | 43,688 | 43 | 9 |
| 128 | 174,760 | 171 | 2 |
| 256 | 699,048 | 683 | 0 |

Each size uses 8 bytes per texel across two RGBA8 images. One stores sRGB color and linear ambient occlusion. The other stores two normal components, roughness and metallic. The shader reconstructs positive normal Z. The codec filters albedo in linear light and matches opposite tile edges at each level. The layer boundaries stop filtered samples from reaching unrelated materials. UV discontinuities in a source mesh still need good authoring.

**What the limit covers.** The allocator charges all layer slots it creates, including empty slots, in both banks with all mip levels. Radius and budget apply to mounted props with procedural finishes. Terrain, sky, actors, simple kit colors and textures, editor previews, worker scratch, backing buffers, driver overhead and delayed resource release are outside this counter. A target-device memory trace is still needed. The upload count limits published materials, so large page allocations or individual uploads can still cause a frame spike.

**When the budget fills.** The nearest user of each distinct recipe determines its distance. The scheduler considers nearby recipes in order, admitting each that fits. A prop waiting for a tile, out of range or over budget displays its original underlying material. Equal-sized swaps can reuse a slot. Changes between sizes can require freeing a partly filled page and reloading other layers. A worker prepares one tile at a time with a bounded queue. Requests that become irrelevant are dropped before publication. On scene exit, shutdown joins outstanding work.

**What the pack stores.** Project files keep recipes. Export writes each distinct base or conditional tile once to the pack. Tile identity includes the codec version, output size and values affecting the pixels. A validated packed tile can be read directly. Missing or corrupt derived data triggers regeneration from the recipe. Zstd compresses the file payload losslessly and uses raw storage if smaller. Loading expands it to the same atlas size as raw storage. On the codec fixtures, 1,235,112 bytes became 780,870 bytes. This 36.78% reduction is specific to those materials.

## Reproduce the tests

The [verification guide](TESTING.md) includes commands for all nine automated groups, the rendered comparison and the [Echo Kiln](SURFACE_TRIAL.md) walk. The GL trial reads the bound textures and tests a separate shader probe at seven mip levels. The rendered checks here used software OpenGL.

A separate [packed travel trial](measurements/05G-texture-scale.json) adds finishes to 6,144 of the 6,241 props in a temporary Weather Archive. A script repeats four English-authored recipes with a different seed at each station. Sixteen gauges share each tile. Across 96 stations, the game loads three of four nearby materials per stop, leaving one at its fallback. The test verifies 288 distinct baked tiles, 96 deferrals, one upload per frame at peak, a four-page world cache and 131,064 bytes of atlas allocation against 133,120 allowed. It checks release after each portal. This is a headless correctness exercise covering the arrival areas. It does not measure sustained rendering of all props or all 384 tiles at once.
