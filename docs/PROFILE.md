# Profile a rendered route

Grove can follow a straight path through a streaming scene, record every draw and check limits written in English. This is a command-line tool. Run it in a graphical desktop session from the project directory. Use a **new** output filename on every run.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 15 --disable-vsync --script tools/profile.gd -- --request "Measure 180 frames. Sprint. Allow 0 stalls. Require 8 cell crossings. Keep peak mounts per frame at most 4." --report my-route.json
```

The built-in **Profile Avenue** brief generates a 54-prop street with one scheduled actor, daylight, trees, lanterns and textured fluted columns. All RPG modules are off. Its 8 m cells, one active ring and three prefetch rings give the player nine active cells and up to forty extra prepared cells. The ordinary game controller receives held movement keys. The profiler tracks actual physics positions and leaves the world file untouched.

Pass `--input examples/tidewatch.brief.txt` or another `.brief.txt` or `.json` file to change the design. Enable streaming and provide a clear path north from spawn in a single zone with no startup menu. Select **Walk**, **Sprint** or **Stand still** in the request. Include a minimum distance or crossings check so that an obstructed player cannot pass a traversal test simply by drawing the same scene.

For a partitioned world, use the [page budget examples](PARTITION_TOOLS.md) to track I/O, pinned records and cache occupancy alongside frame times.

## Recorded trial

[Open the 180-frame trace](measurements/avenue-llvmpipe.json). The trial ran on Godot 4.8 stable, Linux X11, 1280 × 800, GL Compatibility, Mesa llvmpipe with four software rasterizer threads on an AMD EPYC virtual host. The driver warned that changing VSync was unsupported. The window reported VSync mode 0. The captured device used CPU rasterization. **Physical GPU performance remains unmeasured.**

The player covered 74.421 m in 720 physics steps and crossed nine cell boundaries. All 27 entering cells were prepared. The stream mounted 42 models, removed 41 and held movement zero times. A zero stall count means the collision safety check never had to hold movement. Rendering still took more than the target frame time.

| Measured value | Result | Requested limit |
| --- | ---: | --- |
| Frame interval, p50 / p95 / p99 | 117.337 / 173.667 / 259.842 ms | p95 ≤ 16.67 ms missed |
| Viewport CPU, p95 | 139.353 ms | ≤ 12 ms missed |
| Physical GPU, p95 | Unavailable | ≤ 12 ms unverified |
| Software pipeline, p95 | 141.468 ms | Diagnostic only |
| Godot static memory, peak | 67.317 MiB | < 256 MiB passed |
| Linux resident memory, peak | 380.039 MiB | < 1,024 MiB passed |
| Godot render allocations, peak | 36.626 MiB | < 256 MiB passed |
| New models per frame, maximum | 4 | ≤ 4 passed |

Eight limits passed, two were missed and one was unavailable. The process returned 1 and kept the evidence. Use the following command on your target machine to repeat that workload. The report includes the selected driver and device.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 15 --disable-vsync --script tools/profile.gd -- --request "Measure 180 frames. Warm up for 18 frames. Sprint. Keep p95 frame time at most 16.67 ms. Keep p95 CPU render time at most 12 ms. Keep p95 GPU render time at most 12 ms. Keep peak static memory under 256 MiB. Keep peak resident memory under 1024 MiB. Keep peak render memory under 256 MiB. Keep peak mounts per frame at most 4. Allow 0 stalls. Require 8 cell crossings. Require 70 meters traveled. Require 24 prefetch hits." --report my-target.json
```

## Configure a trial in English

Use one sentence per setting, separated by periods or newlines. A repeated limit on the same metric, a missing unit or an unsupported instruction stops the run. Each limit is optional. **Under** is strict and **at most** includes equality.

| Instruction | Options |
| --- | --- |
| `Measure 180 frames.` | 30–7,200 frames. Default 180 |
| `Warm up for 18 frames.` | 12–600 unmeasured draws. Default 18 |
| `Sprint.` | Sprint by default. Walk or stand still are alternatives |
| `Keep p95 frame time under 33.3 ms.` | p50, p95, p99 or max. Use frame time, CPU render time, GPU render time or software render time |
| `Keep peak static memory under 256 MiB.` | Static memory, resident memory on Linux, or render memory |
| `Keep peak mounted models at most 24.` | Mounted models, pending models, mounts per frame, nodes or draw calls |
| `Allow 0 stalls.` | Maximum count of movement holds while pending models block movement |
| `Require 3 cell crossings.` | Minimum cell crossings, meters traveled, prefetch hits or evictions |

Exit code **0** means all requested limits passed or no limits were requested. In the latter case `gates.passed` is null. Exit **1** indicates a miss or a required metric with unavailable or partial measurements. Exit **2** indicates invalid input, a missing renderer, incomplete capture or an output problem. Omitting `--report` prints JSON in the process log. Reports include processor and adapter names and the input filename. Review them before sharing.

## Read the evidence

- **Wall time** uses a monotonic clock between consecutive `frame_post_draw` callbacks. Each interval includes rendering, engine work, possible waits and tracing overhead. It measures frame production. Display scanout and input latency require separate instrumentation.
- **Time controls** use `--fixed-fps 15` to advance four 60 Hz physics ticks per draw on the reference trial. This fixes the simulation step for a reproducible route. The 12 simulated seconds took 22.152 wall seconds after warm-up. Remove `--fixed-fps 15` to measure normal scheduling, then adjust the frame count for equivalent travel.
- **Render timers** come from Godot's viewport queries. They can lag the current frame by several draws. Their work overlaps, so adding CPU and GPU times overstates elapsed time. The software driver’s pipeline timer is recorded separately. A hardware GPU limit requires a device identified as integrated or discrete with positive readings for every sample. Virtual or unclassified devices retain separate raw timings.
- **Memory** uses the Godot static allocator counter, Linux process RSS and Godot render allocation counters. These values overlap. The trace buffer grows during capture and contributes to memory usage. A reported peak is the largest post-draw sample. It can miss brief spikes between samples. There is no deduction for background load or driver memory outside these counters.
- **Trace** records a baseline after warm-up and a row for each measured frame. Cumulative loads, evictions, hits, worker jobs and holds are differenced against the baseline. Distances sum positions sampled after each draw. A crossing counts a change in the player's cell coordinate between consecutive samples. Percentiles use nearest rank. Boot-to-first-draw excludes brief compilation. One short route cannot certify long sessions or other maps.

Run `python3 tools/verify.py --only profile_test` to recompute the saved summaries and limits from the raw rows, check the profiler and route hashes and test the English parser. This audit preserves the missed limits in evidence. A fresh capture requires a display.
