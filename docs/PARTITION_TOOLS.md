# Check a partitioned world

Pass the root JSON file to each command. Keep its adjacent `<filename>.parts/` directory in place. The tools also accept ordinary JSON worlds and English briefs. A missing or damaged remote page causes the design check to fail even if the trial would never visit that area.

## Test an exported design

Run these examples from the project directory with Godot 4.8. In Grove, apply **Signal Atlas** to a fresh project, enable partitioning in English and export to `atlas.json`. Always select new filenames for reports.

```sh
godot --headless --script tools/audit.gd -- --input atlas.json --text "Audit goal Finish"

godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- atlas.json "Complete Finish" --report visit.json
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- --replay visit.json atlas.json

godot --headless --fixed-fps 60 --script tools/endurance.gd -- atlas.json "For 1 lap repeat talk to Pia, choose 1, use main_to_summit, use Beacon, use summit_to_main. Reload every 2 actions." visits.jsonl

godot --headless --script tools/fuzz.gd -- --input atlas.json --text "Fuzz 2 sessions of 4 steps with seed 3" --report sessions.json
godot --headless --script tools/fuzz.gd -- --replay sessions.json
```

For games with the optional combat system, the balance tool also accepts a partitioned project. With a partitioned **Relay Arena** export called `arena.json`, use `godot --headless --fixed-fps 60 --script tools/balance.gd -- arena.json arc 12` to compare starting profiles.

| Tool | Data used during the test |
| --- | --- |
| Audit, fuzz, balance | Inspect an assembled copy of the design. Balance exercises the controller in memory. These are logical or gameplay checks. |
| Walkthrough, endurance | Plan against a checked design, stage a private copy with the same storage settings and boot the stock player from its manifest. Results include `partition` counters. Scratch saves and pages are removed after the player and prefetch worker stop. |
| Profile | Stage a checked copy, release the expanded design and run the player with a rendered viewport. Warm-up, draw samples and cache counters are distinct. |

The walkthrough verifies the original world hash on replay. The page counters can vary between runs as the worker finishes at different times. They are excluded from the input-event replay signature. Fuzz reports embed the full design and have an independent 32 MiB report limit. A large design may still be tested without writing a standalone fuzz report.

## Reproduce a real disk and rendering trial

The [recorded trace](measurements/05D-pages.json) uses the [Tidewatch brief](../examples/tidewatch.brief.txt) with five additional English instructions. From a desktop shell with GL support, run the following once in a fresh output directory relative to the project. The script refuses an existing destination.

```sh
mkdir page-check && (
  cat examples/tidewatch.brief.txt > page-check/paging.brief.txt
  printf '\nEnable world partitioning. Set partition size to 8 meters. Cache 8 world pages. Prefetch 3 partition rings. Set the page budget to 128 KiB.\n' >> page-check/paging.brief.txt
  godot --resolution 800x500 --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 15 --disable-vsync --script tools/profile.gd -- \
    --input page-check/paging.brief.txt \
    --request "Measure 100 frames. Warm up for 18 frames. Sprint. Keep peak resident pages at most 8. Keep peak page cache under 1 MiB. Allow 0 page prefetch errors. Allow 0 stalls. Require 2 cell crossings. Require 35 meters traveled. Require 1 page eviction. Require 1 page hit." \
    --report page-check/trace.json
)
```

The original run used Godot 4.8 stable, Linux X11 and Mesa llvmpipe. It drew 100 consecutive frames after 18 warm-up frames. The player traveled 41.088 m and crossed three 16 m model-streaming boundaries. The disk grid was independently set to 8 m.

| Observation | Recorded result |
| --- | --- |
| Prop payload pages present | 16 |
| Peak resident payload pages | 8 |
| Peak active prop records pinned to mounted models | 19 |
| Additional page reads after warm-up | 22, including 8 demand reads |
| Cache hits, including successful read-ahead | 9, including 2 read-ahead hits |
| Page evictions | 22 |
| Model-streaming movement holds, prefetch errors | 0, 0 |
| 95th percentile wall time per frame | 143.737 ms on a software renderer |

All eight requested gates passed for this small, low-detail route. The fixed simulation cadence does not establish a real-time frame rate. No GPU timing claim follows from this run. The page byte counter measures serialized bytes represented by resident pages. Decoded objects, mounted records, graphics, navigation data and the global index consume additional memory. A cache limit of eight pages can coexist with nineteen mounted objects.

## Other profile instructions

| English | Meaning |
| --- | --- |
| `Keep peak resident pages at most 8.` | Maximum number of cached pages sampled during capture |
| `Keep peak pinned props at most 24.` | Maximum number of active full prop records |
| `Keep peak page cache under 2 MiB.` | Maximum serialized payload represented by the resident cache |
| `Allow 30 page reads.` | Cap additional demand and background reads during the measured interval |
| `Allow 0 page waits.` | Cap waits for an in-flight read |
| `Allow 0 page prefetch errors.` | Cap speculative read errors |
| `Require 2 page prefetch hits.` | Check that background work supplied a later request |
| `Require 1 page hit.` | Check reuse of a cached page |
| `Require 1 page eviction.` | Check a cache replacement occurred |

The [general profile guide](PROFILE.md) covers the other instructions. A gate for unavailable data cannot pass. Run `python3 tools/verify.py --only partition_tools_test` to check the recorded trace against its original brief and profiler, independently recalculate its gates and exercise all five other commands against temporary manifests. The older Profile Avenue measurement remains tied to its [archived profiler](history/CP05C/profile.gd.txt).
