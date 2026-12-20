# Measure one English edit in a large project

How much memory does Grove use to change one object? This benchmark compares the **full workspace** and **focused workspace** on two copies of [Weather Archive](PARTITION_SCALE.md), a generated world with 96 stations, 6,241 props and 385 object pages. The active revision occupies 22,519,407 bytes (21.48 MiB). Its readable instrument charts account for much of the data.

The probe opens each copy, selects `props.gauge_047_00` at a distant station, reads its chart and submits `Color it red.` It checks the proposed change, applies it, drops the workspace, reopens the same revision and reads the instrument again.

## Recorded result in 06

The [05I report](measurements/05I-memory.json) records an earlier run. Its summary used the last high-water reading. Some earlier readings in the same process were slightly higher. For example, the 05I median focused reading at reopen was 134.75 MiB, while the median of each process’s maximum was 135.29 MiB. This release takes the highest reading across all recorded phases for each process, then the median across processes. The [05H report](measurements/05H-memory.json) remains available. The [05G report](history/CP05G/05G-memory.json) is also available. The [05E report](history/CP05E/05E-memory.json) records the first version of this comparison. The [05F rerun](history/CP05F/05F-memory.json) is archived too. This rerun shared its host with release tests, so treat timings as indicative. The benchmark has no zone geometry cap. When a cap is set, previewing a change can load additional pages for the destination zone.

In this headless Linux trial, focused editing reduced median peak process RSS by **73.79%**. Across the three pairs, the peaks ranged from 534.80–535.03 MiB for the full workspace and 140.07–140.21 MiB for the focused workspace.

| Measurement | Full | Focused |
| --- | ---: | ---: |
| Peak process RSS through reopen | 535.01 MiB | 140.21 MiB |
| Baseline process RSS | 136.75 MiB | 136.75 MiB |
| Process RSS after opening | 310.58 MiB | 137.12 MiB |
| Peak Godot static memory | 537.53 MiB | 93.90 MiB |
| Open | 1,867.409 ms | 196.526 ms |
| Select and read | 0.006 ms | 1.791 ms |
| Preview | 933.510 ms | 86.811 ms |
| Apply | 1,860.997 ms | 2,010.971 ms |
| Reopen and select | 1,316.152 ms | 196.373 ms |

Other rendering, simulation and model checks ran on this machine during the measurement. Use these times to understand the work in each phase. Repeat the trial on an idle target device before setting a latency budget. Applying the edit took longer in the focused workspace even though it used less memory.

The [machine-readable evidence](measurements/07-memory.json) includes every observation, the exact engine build, the input manifest hash and the source hashes. The table gives medians of three fresh processes per mode. Each process used the same headless Godot build and loaded the same scripts. The order alternated between pairs. The high-water mark covers the entire process through reopening, including startup. No baseline was subtracted.

### What changed

- **Open and preview.** Focused editing loaded the shared records and routing index at open. It read zero object pages until selection. Reading the full chart required one 55,355-byte page, which the preview then reused.
- **Apply.** The focused writer decoded all 385 object pages one at a time to verify integrity and compute the new save fingerprint. It used 21,336,314 bytes of temporary file space in this trial. It reused 384 object pages and published one replacement, along with updated index information and a new manifest. The workspace also checks file hashes when publishing. Writer counters describe the decode pass and exclude separate integrity reads. Storage work still grows with the project.
- **Browse.** A separate focused process searched each station by ID and location before fetching anything. Those searches required zero object pages. Reading two adjacent gauges per station produced 96 payload reads, 96 hits and 92 evictions with at most four pages cached. The search index, retained objects, temporary data and engine resources also use memory.
- **Check the complete result.** A separate process reopened both outputs and the untouched source for each pair. It validated the gameplay fingerprints and compared every field against the original with only the requested color changed. The verification process is excluded from both memory measurements.

## Reproduce

Run these commands from the directory containing `project.godot` using Python 3 and desktop Godot 4.8. The first runs the workload and writes a new report. The second checks the included report against the current scripts, example files and recorded observations without launching Godot.

```sh
python3 tools/focus_benchmark.py --report my-memory-trial.json
python3 tools/focus_benchmark.py --check docs/measurements/07-memory.json
```

Use `--engine /path/to/godot` to select a binary or `--repetitions 5` to collect more pairs. Choose a new filename for each report. The [driver](../tools/focus_benchmark.py) copies only the required scripts, project settings and bundled fixture into a temporary project. It runs the [probe](measurements/focus_probe.gd) with isolated user data. The current design and its saves are left alone.

## Interpreting the numbers

Linux `VmRSS` measures resident memory at a sample point. `VmHWM` is the process high-water mark, recorded cumulatively in each phase. The report converts the kernel's KiB values to bytes. Godot's own static memory counters cover allocations tracked by the engine. Their scope and accounting differ from process RSS, so do not add the two numbers. On other operating systems the Linux counters and reduction percentage are unavailable.

Phase times exclude process launch and copying the files. The OS file cache was left in place. Timings can vary with storage speed, file caching and competing workloads. Selection includes fetching one full record, and reopening includes selecting that record again. These measurements cover editor data operations in headless processes. A 3D viewport, Godot editor interface, local model and GPU rendering would add costs. The results do not establish a hardware budget or a speedup for unrelated projects.
