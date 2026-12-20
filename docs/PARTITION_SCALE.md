# Test a world beyond 16 MiB

**Weather Archive** is a generated test world for the [partition settings](PARTITION_LANGUAGE.md). Its 96 stations each have 64 instruments with a distinct readable chart. The charts contain 245,760 synthetic daily observations. The first station also contains Grove’s imported armillary. Portal travel, an ordered survey and a color edit exercise the same objects the player can inspect. Combat, inventory, the journal and progression are off.

## Play or reproduce the test

In the release, choose **Project → Scale example · Weather Archive** to preview the editable version or run `godot --main-pack weather-trial/Weather-Archive.pck` to play immediately. The two files in `weather-trial` share a base name. Keep the `.json.parts` directory beside the JSON file for editing. The preview opens in the [zone atlas](FOCUSED_EDITING.md). Choose **Use copy** for a separate editable copy or **Cancel** to keep your current workspace.

Run from the folder containing `project.godot` with desktop Godot 4.8. The routine test uses a disposable directory. It leaves your current design alone.

```sh
python3 tools/verify.py --only partition_scale_test
```

To keep an editable copy and play it, choose a new subfolder name. The following example creates `weather-copy` and refuses to overwrite it on a second run.

```sh
godot --headless --fixed-fps 60 --script tests/partition_scale_test.gd -- --example weather-copy
godot --main-pack weather-copy/Weather-Archive.pck
```

Face the console to your right and press **E** to read its chart. Close the display with **Esc** and use the portal ahead to reach the next station. Complete the survey by inspecting gauge 00 in stations 000, 047 and 095 in order. The last portal leads back to 000. The numbered charts are simulated observations, with no connection to real weather.

For editing, keep `Weather-Archive.json` and `Weather-Archive.json.parts` together. For another copy, open the JSON via **Project → Import world or browser Grove JSON**. Review the proposal before applying it. Applying a replacement changes the current design. Export a copy first to keep both.

## Change the settings

The [generator](../tests/partition_scale_test.gd) creates the large synthetic grid with code so it can repeat the same workload. It configures partitioning and model streaming through the English compiler. Here are the relevant lines.

```text
Enable world partitioning
Set partition size to 32 meters
Cache 4 world pages
Prefetch 0 partition rings
Set the page budget to 256 KiB
Enable navigation and streaming
Set cell size to 8 meters
Set active radius to 1 cell
Prefetch 1 ring
Load 6 models per frame
Set world extent to 96 meters
```

This deliberately turns off speculative **disk** reads to isolate demand loads. Model streaming remains on. Try `Prefetch 1 partition ring` to test read-ahead instead. For supported limits see [partition controls](PARTITION_LANGUAGE.md). On a fresh copy, select `props.gauge_047_00` and try `Color it amber`. The automated run uses teal for that edit.

## What the run measures

The [checkpoint report](checks.json) records two lines from this test. `PARTITION_SCALE` covers creation, editing and play from the design files. `PACKED_ARCHIVE` comes from a [second Godot process](../tests/partition_pack_probe.gd) that launches the generated game pack.

| Measurement | Observed result |
| --- | --- |
| Compact equivalent with partitioning removed | 21,416,277 bytes, about 20.42 MiB. The single-file validator rejects it. |
| Current revision, excluding backups and older pages | 22,519,407 encoded bytes, including 52,285 bytes of manifest and 1,030,570 bytes of shared data and index. |
| Prop data | 21,436,552 bytes across 385 payload pages for 6,241 props. |
| One selected color change | 384 of the 385 payload pages reused. Index pages that point to the changed payload also need updating. |
| Start from the design files | 2 payload pages, 277,846 bytes, and 6 mounted props. Including the manifest and shared files, initial encoded design reads total 1,360,701 bytes, about 6.04% of the revision. |
| Cross a disk boundary on foot | Keyboard movement covers 56 m across 7 streaming cell boundaries in the same scene. The player can read the remote chart, restore the start and travel through a portal. |
| Packaged game | 96 portal transitions, 96 inspected charts, at most 4 cached pages and 6 mounted props. Returning to the first region restores the imported mesh. Loading the saved halfway point restores the edited chart and partial survey. |

The test drives the player with movement keys on the ground. It calls the game’s ordinary interaction and save methods for the portal circuit. The page cache reports encoded sizes. Decoded objects, the global index, the shared game state, mounted models, engine memory and GPU resources also have costs. This scale test uses the full editor. See the separate [focused editing comparison](FOCUS_BENCHMARK.md) for editor memory. The fixture uses headless Godot and a regular grid. It establishes correctness for this workload. Dense graphics, unpredictable storage delays and sustained frame times on a target device still need measurement.
