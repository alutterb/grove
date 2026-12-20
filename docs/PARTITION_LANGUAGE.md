# Describe how the world is stored

Grove keeps an empty project in one file by default. In **English**, enter one instruction per line. In **Brief**, separate the same instructions with periods. Review the changes in **Preview**, then choose **Apply**. Neither mode needs a model. Existing object IDs and gameplay systems stay in place.

```text
Enable world partitioning
Set partition size to 48 meters
Cache 12 world pages
Prefetch 2 partition rings
Set the page budget to 256 KiB
```

Each setting can be changed independently. Specifying one setting also turns partitioning on. Repeating `Enable world partitioning` retains the current values. Numeric controls accept whole numbers.

| English example | Default | Range | Effect |
| --- | --- | --- | --- |
| `Partition the world.` | Off | On or off | Store one manifest with its associated pages. |
| `Use 48-meter partitions.` | 32 m | 8–256 m | Group full prop records by zone and square on the X/Z plane. Smaller squares can localize edits but create more files. |
| `Cache 12 world pages.` | 8 pages | 1–64 pages | Bound the running game's cache of decoded prop pages. Active objects and shared records also use memory. |
| `Prefetch 2 partition rings.` | 1 ring | 0–4 rings | Read nearby pages ahead of movement. Zero turns off speculative reads. |
| `Set the page budget to 256 KiB.` | 512 KiB | 64–4,096 KiB | Target an encoded page size. A record stays whole, even if it exceeds the target. One KiB equals 1,024 bytes. |
| `Show partition stats.` | Hidden | Show or hide | Show the partition monitor during play. `Hide partition stats.` turns it off without changing page settings. |
| `Disable world partitioning.` | — | — | Return to one document and clear overrides. The candidate must fit the single-file limit before it can replace the project. |

To watch page use, add `Show the partition monitor.` or `Show partition stats.` to a brief and play the applied revision. `Hide the partition monitor.` leaves the cache and prefetch settings in place. Hiding the monitor in a single-file world leaves it untouched.

## Partition size, model streaming and walls

A page contains saved data. A streaming cell controls which models Godot instantiates in the game. A building partition divides a room. These three settings are independent. Try this in a new empty project.

```text
Enable streaming.
Set cell size to 16 meters.
Prefetch 3 rings.
Build a gallery named Loft at (0, -10).
Add a partition across Loft.
```

Then apply the first English block. The prop pages use 48 m squares. The model cells stay 16 m wide, and the gallery keeps its inside wall. Changing storage settings alone leaves [streaming and navigation](LIVING.md) unchanged. When model streaming is off, many objects in the starting zone may be needed immediately. Try [streaming](LIVING.md) as well if you want a smaller active area.

The page cache covers full prop records. The runtime also keeps a shared index and simulation records, and the full editor opens the complete design. [Focused editing](FOCUSED_EDITING.md) has a separate editor cache and local preview. More cached pages may help when revisiting a dense region. A larger prefetch distance increases background work, and a cache miss can still pause the player. Test on the intended device.

## Use a local model

After [configuring a model](MODELS.md), send explicit world assignments as a team brief with `tools/direct.gd --mode team` ([command line](BRIEFS.md#use-the-same-workflow-from-a-terminal)). The following requests were tested in succession against the gallery above.

```text
@partition world: Each world partition should be 48 meters wide.
@partition world: Keep 12 world pages in memory.
@partition world: Read ahead by 2 partition rings.
@partition world: Limit the data in a page to 256 KiB.
@partition world: Show the partition monitor during play.
```

For a single request in the prompt bar, select the current zone or the world and start the prompt with `@partition`. The specialist's entry in [grove.agents.json](../grove.agents.json) defines its model and system prompt. It proposes one English instruction for storage settings only. The local compiler checks ranges, merges the setting into the full configuration, and rejects attempts to change simulation, object records or file paths. Approve the proposed values after review. Free phrasing may require a retry.

A team brief can combine independent page settings. Conflicting values for the same control stop the preview. To resolve a conflict, explicitly add `Keep the first proposal for partition.cache.` or `Keep the last proposal for partition.cache.` to the brief. The other controls are `partition.size`, `partition.prefetch`, `partition.page_kib` and `partition.monitor`. Use `partition` for conflicting on/off instructions.

For repeatable checks, run `python3 tools/verify.py --only partition_language_test` from the project folder. Add `--live writer.gguf artist.gguf` with your loaded filenames to check local model replies against the full expected world. This test uses the first model for the four page requests and the monitor request.
