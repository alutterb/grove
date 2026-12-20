# Playing a partitioned world

A disk partition groups object records by zone and position. A streaming cell controls which objects currently have a 3D model and a collider. The two sizes can differ. Both systems are optional, and neither requires combat, inventory, a journal or progression.

## Two rooms with no simulation clock

Try this in **Brief** on an empty project, then **Preview → Apply → Play**. A cache of one page makes it easy to see what changes when you switch zones.

```text
Call the game "Canvas".
Disable combat, inventory, progression and journal.
Enable world partitioning. Cache 1 world page. Prefetch 0 partition rings.
Set partition size to 16 meters.
Set the style of Main to oasis. Start in Main at (2, 4).
Add an industrial zone called Loft.
Add a key named Token. Add a pickup named Ticket in Main at (1, 2) for Token.
Add a portal named Entry in Main at (3, 2) to Loft at (2, 4).
Add a portal named Exit in Loft at (1, 2) to Main at (2, 4).
Add a fluted urn named Vessel in Loft at (3, 2).
Give Vessel 48 sides. Give Vessel detail distances of 5 and 12 meters.
Finish Vessel with weathered copper.
Set the text of Vessel to "Weather fills the bowl."
Add a goal named Visit: collect Ticket then enter Loft then use Vessel.
When Visit is complete set seen true.
When seen is true finish Vessel with polished jade marble.
```

Take the ticket on the left, use the entrance on the right and read the vessel in the Loft. Return to Main. The ticket stays collected even after its page has been evicted. Save in the Loft and try a different partition size. The same save can resume there. The note, surface change and mesh settings are independent of how the two rooms are stored.

## A route across storage cells

Use a fresh project for this brief. Both systems are enabled with eight-meter cells. The object loader keeps up to two parsed pages in its cache, and the model streamer mounts at most two new models per frame after startup.

```text
Call the game "Print Shop".
Enable world partitioning. Set partition size to 8 meters.
Cache 2 world pages. Prefetch 0 partition rings. Set the page budget to 64 KiB.
Enable navigation and streaming. Set cell size to 8 meters. Set active radius to 1 cell.
Prefetch 2 rings. Load 2 models per frame. Set world extent to 64 meters.
Start in Main at (4, 4).
Set the biome of Main to meadow.
Raise a hill named Crest in Main at (4, -28) by 3 meters with radius 32.
Flatten a pad named Top in Main at (4, -28) to 3 meters with radius 8.
Add a blue lantern named Blue in Main at (1, 2).
Add a sign named North in Main at (1, -12).
Set the text of North to "The print is uphill."
Add a tree named Pine in Main at (1, -20).
Add a wall named Panel in Main at (4, -28).
Set the text of Panel to "The exhibit continues outside."
To finish, use Panel.
```

Walk straight uphill toward Panel, then press **E** when it comes into reach. The full wall record loads before the player reaches the collider. Changing the number of partition prefetch rings affects speculative file reads. Changing the model streaming radius affects visible geometry and collision coverage.

## What stays in memory

- Startup reads the manifest, shared records, zone data, actor schedules, other gameplay tables and a compact index of props. The index preserves coordinates, collision dimensions, links and gameplay requirements. A distant goal can point to an object before its material or text has loaded.
- The active zone receives its full object records on demand. With model streaming off, the whole active zone mounts on entry. With streaming on, only objects in the active window mount, including oversized colliders that extend into it. Shared gameplay data and the spatial index remain resident.
- A mounted object keeps its own record until it leaves the model window, changes zones or is collected. A small cache can evict the original page while a visible object still needs that record. The page count limits cached pages, not total memory. A background read, mounted records, physics objects, graphics resources and the routing index consume additional memory.
- Reading a required page can block the main thread, including on initial entry and fast travel. The streaming controller holds movement near a pending collider. A missing, corrupt or inconsistent required record stops play with a diagnostic and blocks saves. A failed speculative read alone does not stop play.
- The running game, including its **Restart** command, stays on the manifest opened at launch. Reopen Play to use newly published edits. Keep the corresponding page directory intact for running sessions and any retained manifests.

## Save identity

Changing the partition size, cache, prefetch rings, page budget or monitor visibility preserves the gameplay revision. Converting between partitioned and single-file storage also preserves it if gameplay data is unchanged. Transporting an authored project requires the manifest **and** its matching `.parts` directory. A playable Godot pack bundles its referenced files.

Content edits, including remote object text, still change the revision. Use the [migration workflow](MIGRATION.md) to review compatibility. The simulation and model streaming settings remain part of the game design. Do not change those settings in the same edit if you intend to preserve save identity through a storage-only conversion.

## Repeat the checks

Run `python3 tools/verify.py --only partition_play_test` from the project directory. The test uses private temporary worlds and save slots. It checks round trips with and without simulation, reads old saves after repartitioning, exercises approval for a later content edit and tests rejection of malformed records. The trail test moves with keyboard input, verifies an uphill collision and repeats with a truncated future wall page.

Runtime diagnostics are available through `game.partition_stats()`. Inspect `enabled`, `pinned` and `error` on any game. In a partitioned run, `resident` and `peak` count cached pages, `bytes` measures the encoded size of cached pages, and `reads` includes demand and speculative reads. The active model count is available independently through `game.stream_stats()`.
