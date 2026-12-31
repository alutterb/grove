# Build a world that loads as you travel

Grove starts with an empty sky and saves small projects as one file. Turn on partitioning when you want the game to read detailed objects as players approach them, or when a project outgrows that file. Nothing about partitioning requires a character, quest, economy, inventory or combat system.

## Take the first trip

1. Open the **Grove** tab in Godot 4.8. If you have work you want to keep, **Project → Export JSON...** first. [Preview Sky Post](BRIEFS.md#preview-a-sample-brief) using `examples/sky_post.brief.txt`.
2. In the preview, choose **World partitions**. Each filled square holds one or more objects. Select a square, then an object to frame it. The inspector lists the number of pages, the amount of data and the cell coordinates. **Apply** commits the whole brief.
3. In **English**, paste these lines and press **Preview**.

   ```text
   Set partition size to 8 meters.
   Cache 5 world pages.
   ```

4. Inspect the new map. Smaller squares can group the objects differently. Click **Apply**, then **Play**. **WASD** moves, the mouse aims, **E** interacts and **Esc** closes a note.
5. Read the console, follow the lanterns uphill and use the arch. Ring the bell at the snowy station. Watch the monitor as the game switches zones and reuses its five cache slots. Use `Hide partition stats.` before exporting a clean version.

The [Sky Post brief](../examples/sky_post.brief.txt) contains the full two-zone design. Use **Project → Tools → World partitions** to inspect any saved design, including one with partitioning turned off.

## Change an existing world

Use one line per instruction in **English**, or join them with periods in **Brief**. These are independent choices. The first group sets the storage layout, read-ahead policy and live monitor.

```text
Enable world partitioning
Set partition size to 32 meters
Set the page budget to 256 KiB
Cache 8 world pages
Prefetch 1 partition ring
Show partition stats
```

The second group limits how many 3D objects Grove creates near a player. If an entire zone fits comfortably on screen, you can leave this group out. Disabling model streaming loads all active-zone props together.

```text
Enable streaming
Set cell size to 16 meters
Set active radius to 1 cell
Prefetch 2 rings
Load 6 models per frame
```

| When you want to… | Try this |
| --- | --- |
| Reduce unrelated data read on a long sparse route | Reduce partition size. For dense clusters, reduce the page budget. Check the resulting page count before applying. |
| Reduce repeated reads on a backtracking route | Increase the cache or adjust disk prefetch. Watch reads, hits and evictions in both directions. |
| Measure the cost of loading on demand | Use `Prefetch 0 partition rings.` with the same route. This leaves model prefetch unchanged. |
| Update a remote object | Select its zone, click its cell on the map and select the object. Edit it in English and review the affected fields. Large reviews show 80 changes at a time. Apply and Discard affect the full proposal. |
| Change how pages are grouped without losing a save | Apply a revision that changes only partition settings. Other changes may require [save migration](MIGRATION.md). |
| Share a playable version | Choose **Project → Build playable pack**. To share editable data, export to a fresh folder and keep the JSON beside its matching `.json.parts` folder. |

## What stays in memory

The runtime retains shared definitions, including actors and terrain, and an index describing how to locate objects. It reads and checks full prop records when needed. Mounted objects, in-flight reads, shared records, models and textures also cost memory outside the page cache. A page target controls encoded size, and one indivisible record can exceed it. Full editing holds the entire graph. [Focused editing](FOCUSED_EDITING.md) loads nearby objects on demand, checks the routing graph and streams through each payload when saving. Older pages remain on disk to support backups, undo and open game sessions.

The [96-station test world](PARTITION_SCALE.md) demonstrates storage and traversal beyond the old single-file limit. The [software-rendered trace](PARTITION_TOOLS.md) records timings on a separate scene. Both leave sustained dense-world performance on real target hardware open.

## Reference

- [English commands, ranges and the optional local specialist](PARTITION_LANGUAGE.md)
- [Files, version control and recovery](PARTITION_STORE.md)
- [Travel, gameplay and save compatibility](PARTITION_PLAY.md)
- [Page cache and background I/O](PAGE_CACHE.md)
- [Test, profile and audit a partitioned project](PARTITION_TOOLS.md)
- [Reproduce the large-world experiment](PARTITION_SCALE.md)
