# Echo Kiln

Change one sculpture while five others compete for the same texture memory. This two-room example uses ordinary interactions and a single game flag. Combat, inventory, progression and the journal stay off.

## Build the studio

Start with a blank project. Paste this into **Brief**, then choose **Preview → Apply → Play**. The offline parser understands the entire brief. To watch the budget during play, change the last sentence to `Show texture stats.`

```text
Call the game "Echo Kiln".
Disable combat, inventory, journal and progression.
Enable world partitioning. Set partition size to 8 meters. Cache 3 world pages.
Enable streaming. Set cell size to 8 meters. Set active radius to 1 cell.
Start in Main at (0, 5).
Add a console named Fire at (-1.8, 3.2).
Add a console named Cool at (1.8, 3.2).
Add a fluted vase named Reed at (-1.5, 0).
Finish Reed with weathered copper. Set Reed's finish seed to 17.
When fired is true finish Reed with glazed jade ceramic.
When fired is true set Reed's UV scale to 3.
Add a bell named Chime at (1.5, 0).
Finish Chime with weathered copper. Set Chime's finish seed to 18.
Add a fluted urn named Drum at (3.5, 0).
Finish Drum with weathered copper. Set Drum's finish seed to 18.
Use triplanar mapping on Drum. Rotate Drum's UVs by 30 degrees.
Add a column named Pipe at (-3.5, 0).
Finish Pipe with weathered copper. Set Pipe's finish seed to 19.
Add a bowl named Gong at (5.5, 2).
Finish Gong with weathered copper. Set Gong's finish seed to 20.
Add a spire named Coda at (-5.5, 10).
Finish Coda with brushed brass.
Add a goal named Ignite: use Fire. When Ignite is complete set fired true.
Add a goal named Quench: use Cool. When Quench is complete set fired false.
Add an empty zone named Loft.
Add a portal named Stair in Main at (0, -22) to Loft at (0, 4).
Add a portal named Return in Loft at (-1.8, 1) to Main at (0, 5).
Add a column named Recorder in Loft at (1.8, 1).
Finish Recorder with walnut oak.
Enable texture streaming.
Set texture resolution to 64 pixels.
Use 4 layers per atlas.
Set the texture budget to 176 KiB.
Stream textures within 8 meters.
Upload 1 texture per frame.
Set texture compression to Zstd.
Hide texture stats.
```

## Walk the route

1. Start between the two consoles, facing the sculptures. Chime and Drum share one copper texture. Drum projects it along three axes at a 30° rotation. The other three pieces use different seeds. All five fit in four layers.
2. Look left at **Fire** and press **E**. Reed changes from copper to a green glaze with three repeats. Only one layer needs replacement. The other four sculptures keep their meshes, materials, textures and layer assignments.
3. Turn around and approach the brass spire **Coda**. At spawn it is the farthest of six objects within eight meters, so it starts with a fallback material. It gains its detailed finish as you move closer.
4. Return to the start. Walk between the consoles and through the middle of the sculpture display to **Stair**. Use it to enter Loft, where **Recorder** uses oak. Take **Return** back to the studio. Reed should still be glazed.
5. Use **Cool** on the right to restore the copper. Each console completes a one-time goal. Restart to repeat the sequence.

## Reproduce the checks

Run from the folder containing `project.godot`. The [automated walk](../tests/surface_trial_test.gd) uses the keyboard controls, saves the glazed studio in a disposable slot and reloads it after cooling. It builds and exports the world from the English brief before starting play.

```sh
python3 tools/verify.py --only surface_trial_test
```

For readback from the bound shader textures, run with a desktop OpenGL display.

```sh
godot --rendering-method gl_compatibility --fixed-fps 60 --script tests/surface_trial_test.gd
```

The `SURFACE_TRIAL` line reports the measurements in JSON. The seven recipes include both finishes for Reed, three other copper seeds, brass and oak.

| Probe | What it checks |
| --- | --- |
| Channels | Every base texel matches the source albedo, ambient occlusion, normal X and Y, roughness and metallic values. Reconstructed normal Z must differ by less than 0.02. |
| Repetition | Both pairs of opposing edges match on both packed images of each recipe at all seven levels, from 64 × 64 to 1 × 1. This checks tiling within a recipe. |
| Live materials | The walk checks 54 image layers. Headless mode compares all uploaded mip levels using a CPU mirror. The OpenGL path reads the active material’s textures and compares the base pixels because Godot 4.8 regenerates lower mips on readback. |
| Budget | Four layers × two RGBA8 images × 5,461 pixels including mips × four bytes = 174,752 bytes. The configured ceiling is 180,224 bytes, with at most one layer upload per frame. |
| Storage | Raw and Zstd byte counts include encoded tile headers. Compression reduces storage size for the set. Both modes use the same decoded atlas layout. |

The budget covers allocated texture layers, including unused slots. Worker buffers, the test’s reference images, GPU driver overhead and other scene resources are separate. A passing software-renderer run establishes functional behavior only. Measure frame time and memory on the devices you intend to ship to.
