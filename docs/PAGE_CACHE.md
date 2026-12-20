# Tuning what the player loads

Imagine a walk from a courtyard to a distant observatory. The game needs the position of the observatory for wayfinding. It can wait to load the detailed sculpture inside until you approach. A **partition** is a square address in one zone. A **page** stores the full records for a group of objects at that address. Dense partitions may have several pages.

## Try it from a blank project

Select **English** and paste these lines. Choose **Preview**, inspect the edits, then **Apply** and **Play**. These settings work with every game module turned off.

```text
Enable world partitioning
Set partition size to 32 meters
Set the page budget to 256 KiB
Cache 12 world pages
Prefetch 1 partition ring
Enable streaming
Set cell size to 16 meters
Set active radius to 1 cell
Prefetch 2 rings
Load 6 models per frame
Set world extent to 128 meters
Start in Main at (4, 7)
Add a gold lantern named Guide at (3, 3)
Add a column named East at (7, -35)
Add a column named West at (1, -35)
Add a fluted urn named Moon at (4, -72)
Finish Moon with glazed cobalt ceramic
Give Moon 48 sides
```

Walk forward between the columns to reach the urn. The initial partition at X 4, Z 7 has coordinates (0, 0). The columns share partition (0, −2), and the urn belongs to (0, −3). Crossing Z 0 changes the player’s partition to (0, −1), bringing the columns within the configured read-ahead window. To compare with demand loading alone, apply `Prefetch 0 partition rings` and play again.

Two controls affect this walk.

- **World partitioning** controls how the project stores and retrieves object records. `Prefetch 1 partition ring` considers the current partition and its eight neighbors within the current zone. The nearest occupied partitions get priority. `Cache 12 world pages` limits how many decoded pages remain available for reuse.
- **[Model streaming](LIVING.md)** controls which 3D models and colliders the game mounts. `Prefetch 2 rings` prepares placement data for the active cells and a wider ring. Without streaming, the game mounts all objects in the current zone, so crossing into a dense zone can still require many immediate reads.

The two grids can use different widths. To reduce demand reads on a frequent path, increase the page cache or the read-ahead radius, then retest. For large individual reads, reduce the page budget. This budget is a target because a single object stays together even when its record exceeds the requested size. See [partition commands](PARTITION_LANGUAGE.md) for ranges and alternate wording.

## How the cache handles movement

At each new partition or zone, Grove builds a finite list of nearby pages. It ranks cells by distance to their nearest edge at the crossing and stops when the cache could hold all selected pages. One worker at a time reads, verifies, decodes and freezes a page. New crossings replace the queue and invalidate earlier jobs, even when a previous read finishes during a portal transition. Pages already verified for the same open revision may remain in the cache for the return journey.

Demand loading refreshes the age of a page. At capacity it evicts the least recently used page. Background prefetch protects pages already selected for the current window. A mounted object keeps a reference to its own record, so evicting the page does not remove its live model. The game releases that reference when the object leaves play. Replacing a world joins the old worker before opening the new cache.

A missing neighboring page is recorded as a prefetch error. The next request retries the read. If a required object still cannot be verified, play stops with an error identifying the object and page. Restore the matching project revision and its page directory before reopening. Avoid mixing a manifest from one export with pages from another.

## Reading measurements

The player controller exposes `partition_stats()` for a partitioned game.

| Field | Interpretation |
| --- | --- |
| `capacity`, `resident`, `peak` | Configured page count, current occupancy and maximum observed occupancy. |
| `bytes`, `peak_bytes` | Serialized byte lengths represented by resident pages, now and at the high point. |
| `pages`, `pinned` | Total object pages indexed for this revision and number of full object records retained by mounted models. |
| `reads`, `demand_reads`, `bytes_read` | Completed page read attempts, attempts on the calling thread and encoded bytes successfully read. Includes discarded completed jobs. |
| `hits`, `prefetch_hits`, `waits` | Requests served from the cache, first uses of prefetched pages and requests that had to wait for a matching in-flight read. A prefetch hit can include a wait. |
| `worker_jobs`, `pending`, `discarded` | Reads scheduled in the background, outstanding jobs and queue entries, and results superseded by a newer crossing. |
| `prefetch_errors`, `last_prefetch_error`, `error` | Failed speculative reads, latest diagnostic and any error blocking play. |

The count limit applies to resident object pages. Decoded data can occupy more memory than the original bytes. The global catalog, routing index, mounted records, worker buffers, a synchronous read in progress and Godot resources use additional memory. In particular, `peak_bytes` cannot establish a process memory budget. The full editor assembles the whole project. The [focused editor](FOCUSED_EDITING.md) has its own cache and visible object limit.

## Reproduce the check

From the project folder, run `python3 tools/verify.py --only page_cache_test`. The [test](../tests/page_cache_test.gd) creates temporary pages, moves across positive and negative coordinates, changes zone repeatedly, verifies least-recently-used eviction and tests missing, damaged and restored files. Its dense cell stores 42 records in three pages. With a two-page cache it reached two residents and 129,150 encoded bytes in the measured run.
