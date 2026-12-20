# High Line

![A stair rises from the street toward the first span](measurements/08-district/00-start.webp)

High Line is a scale test for stacked spaces in one continuous district. The player climbs a stair, walks through four salons, descends a ramp, then returns along the street under the same structures. The buildings flank both sides of the route. Ari walks beneath a bridge that the player crosses twice, first overhead and then on foot at street level.

## Try the editable district

For the editable files use the High-Line folder in Grove-CP08-Examples.zip. A standalone pack also ships in docs/measurements/08-games. Launch it with Godot 4.8 from the directory containing the pack.

```sh
godot --main-pack High-Line.pck
```

Walk straight ahead with **W**, keep to the center of the doorways and follow the raised walk to the far ramp. Pass its base, sidestep right about five meters, turn around, walk alongside the ramp and turn right into the opening under the bridge. Return through the ground-level passages. **F5** saves the current position, including elevation. **F9** restores it.

In a spare Grove project, choose **Project → Import world or browser Grove JSON** and open `High-Line.json`. Keep its adjacent `High-Line.json.parts` directory. Review the proposed replacement before applying it. For a smaller project, paste `High-Line.txt` into English on a blank world. It builds just the connected route and the eight lights. Then try a targeted edit.

```text
Set the style of Salon0 to gallery.
Paint Salon0 #569d99.
Disable windows on Salon0.
Move Sconce0 onto Salon0 at (2, 54).
```

Use two proposals in focused mode. Select Salon0 and apply the first three lines together, then select Sconce0 and apply the last line. The [focused edit test](measurements/district_edit.gd) ran those two requests on a private copy of the full district. It reopened and compared every record, including Passage0 below the salon. Only the requested fields changed. Two undos and two redos recovered the exact manifest hashes.

Each preview fetched one prop page. Each commit wrote one prop page and reused 3,089. Publication still read all 3,090 prop pages to validate the revision, plus index and manifest work. The [recorded edits](measurements/08-district/edit.json) separate preview reads from writer activity.

[Walkable structures](LEVEL_ENGLISH.md) covers the supported wording, and [walking between floors](LEVEL_PLAYER.md) explains how the controller and saves use elevation.

## What the sample measures

The [builder](measurements/district_build.gd) generates fourteen English requests and feeds them to the same local compiler and whole-world validator used for editing. It can also replay the text files in the sample. The default layout uses 12,517 instructions. The build exports the partitioned world, reopens it, compares canonical records and creates the playable pack from the reopened data. The [build report](measurements/08-district/build.json) records hashes and batch sizes.

| Workload | Contents |
| --- | --- |
| Authoring | One route, one resident roster and twelve pairs of streets |
| World | 8,481 props, including 2,329 structural pieces, plus 80 ground patrols |
| Central route | 25 structural pieces, with stairs and a ramp at the ends of sixteen spans |
| Side streets | 768 repeated buildings with three floors and eight props each |
| Disk | 3,090 prop pages, 7 catalog pages, 8 m cells and a 12-page cache |
| Runtime | A 5 × 5 active cell window, a 7 × 7 prefetch window and an eight-model creation budget per process frame while moving |

The loaded routing index and the objects pinned by currently mounted models are additional to the page cache. Initial region construction and full reloads mount the starting window synchronously. The movement budget applies as the player crosses cell boundaries.

The [keyboard driver](measurements/district.gd) starts the exported game and feeds physical key events through Godot. It pushes against a rail, saves on the upper floor with **F5**, moves about six meters, restores with **F9** and checks the rebuilt region and player position. It follows Ari through eviction and remounting. The return path visits the same six horizontal locations within 20 cm at a different height.

| Upper salon | Passage below |
| --- | --- |
| ![Inside Salon0 at four meters](measurements/08-district/03-studio.webp) | ![Below Salon0 at street level](measurements/08-district/27-tunnel.webp) |

## Recorded traversal

Godot 4.8 ran the exported pack at 60 physics ticks per simulated second. In each pass, the player crossed 38 cell boundaries, visited 23 distinct cells and stayed supported on all 6,135 measured ticks. The maximum height error against the designed floor or slope was 3.6 cm. At most 74 models were mounted at once and the page cache peaked at twelve. Ari returned as a new mounted model with the ongoing patrol state.

The driver measured approximately 309.73 m per run. It sums three-dimensional movements, including the lateral rail test and the short walk after saving. The return displacement caused by loading is excluded. A sample of player and cell state is recorded every sixty ticks. The 29 images show the next completed draw at each stop, up to six physics steps after the marker.

| Run | Checks | Wall time after warmup | Median interval | 95th percentile | 95th percentile at crossings |
| --- | ---: | ---: | ---: | ---: | ---: |
| [Headless](measurements/08-district/headless.json) | 43 | 17.6 s | 1.4 ms | 7.2 ms | 40.4 ms |
| [480 × 300, timing only](measurements/08-district/rendered.json) | 43 | 232.4 s | 252.4 ms | 541.1 ms | 711.7 ms |
| [640 × 400, 29 captures](measurements/08-district/photos.json) | 101 | 389.8 s | 335.6 ms | 723.7 ms | 848.9 ms |

The graphics runs used Mesa llvmpipe on a shared Linux host. The 480 × 300 pass advanced eight process frames per simulated second. The 640 × 400 pass advanced ten and included image readback and WebP encoding. Headless advanced sixty. These fixed rates set the simulation step. The observed wall times reflect software rendering and contention on this machine.

Each interval starts at the first observed physics tick of a process frame and ends at the first tick of the next one. A crossing interval includes the whole frame in which the streaming center moved. It includes ordinary simulation and any rendering work, so it cannot isolate streaming cost. The first twelve physics ticks are excluded. The full-run intervals include the save and reload. Each pass is a single observation.

## Scope

This is one synthetic route in a repeated district. The upper floors of the side buildings are sealed scenery. The sample exercises ground patrols and player traversal, leaving multilevel NPC pathfinding open. The builder expands a deterministic design into supported English. These results say nothing about how often a model interprets an arbitrary brief successfully or how much unique content a team can produce. Measure graphics performance separately on target hardware.

## Repeat the test

From GroveGodot, run the short keyboard regression in a headless process.

```sh
godot --headless --fixed-fps 60 --script tests/levels_district_test.gd
```

For the full run on Linux, use an empty working directory. The following example produces a new district, then replays that pack with an isolated save directory. The driver refuses to run over an existing quicksave or backup.

```sh
out="$(mktemp -d)"
driver="$PWD/docs/measurements/district.gd"
godot --headless --script docs/measurements/district_build.gd -- "$out"
cp "$out/High-Line.build.json" "$out/build.json"
godot --headless --script docs/measurements/district_edit.gd -- "$out/High-Line.json" "$out/edit.json"
HOME="$out" XDG_DATA_HOME="$out/data" godot --headless --fixed-fps 60 \
  --main-pack "$out/High-Line.pck" --script "$driver" -- "$out/headless.json"
python3 docs/measurements/district_verify.py --reports "$out" --sample "$out" --headless-only
```

To rebuild edited source, copy the sample's `High-Line.txt` and `Streets` directory into the output directory first and append `--replay` to the builder command. The default generator overwrites those text files. The benchmark expects the original layout, counts and names.

With a display attached, run the timing and photo passes in the same shell. Keep the game window in focus and leave the keyboard and mouse alone. The recorded measurements used software rendering on Linux. Omit `LIBGL_ALWAYS_SOFTWARE=1` and `LP_NUM_THREADS=3` to test the local graphics hardware instead.

```sh
export LIBGL_ALWAYS_SOFTWARE=1 LP_NUM_THREADS=3
HOME="$out" XDG_DATA_HOME="$out/data" godot --audio-driver Dummy \
  --rendering-method gl_compatibility --fixed-fps 8 --resolution 480x300 \
  --main-pack "$out/High-Line.pck" --script "$driver" -- "$out/rendered.json"
HOME="$out" XDG_DATA_HOME="$out/data" godot --audio-driver Dummy \
  --rendering-method gl_compatibility --fixed-fps 10 --resolution 640x400 \
  --main-pack "$out/High-Line.pck" --script "$driver" -- "$out/photos.json" --photos
python3 docs/measurements/district_verify.py --reports "$out" --sample "$out"
```

Run `python3 docs/measurements/district_verify.py` without options to check the recorded evidence. To also check every supplied page, prompt and pack hash, add `--sample /absolute/path/to/Grove-Examples/High-Line`. The verifier uses Python 3's standard library.
