# Saving and transporting a partitioned world

A new project opens with one empty sky and one editable file. Use **English** to describe how Grove should divide the design. No model, server or game module is required.

```text
Enable world partitioning
Set partition size to 32 meters
Set the page budget to 512 KiB
Cache 8 world pages
Prefetch 1 partition ring
```

Choose **Preview → Inspect world partitions** to check the layout. **Apply** saves the manifest and its pages. Your zones, objects, links and player progression stay the same when a revision changes storage settings alone. See [all partition controls](PARTITION_LANGUAGE.md) and [how the game reads pages](PARTITION_PLAY.md).

## What belongs together

| File or directory | Purpose |
| --- | --- |
| `world/game.json` | The current manifest. It records the layout, gameplay fingerprint, table names, page hashes, record counts and byte sizes. |
| `world/game.json.parts/` | The referenced JSON pages. Each filename comes from the SHA-256 of its content. Two revisions may share a file. |
| `world/game.json.bak` | The previous root. A partitioned backup reads from the same `.parts` directory. An older single-file backup can stand alone. |

- **Keep editing on another computer.** Use **Project → Export current world** in a new, empty directory. Send the exported JSON and the adjacent folder whose name ends in `.json.parts` together. Preserve both names. In the other Grove project choose **Project → Import world or browser Grove JSON** and select the exported JSON. Review the replacement before applying it. Imported geometry travels with its records. Custom voice files or other external dependencies may also need to travel with your project.
- **Share a playable game.** Choose **Project → Build playable pack**. The Godot pack embeds a runtime manifest, its referenced pages and the required game resources. It excludes retired pages, editor settings, model profiles, author-only lore and theme notes. See [packing and testing](TESTING.md).
- **Save a milestone.** Commit the manifest and page directory together in version control. Keep a separate copy of your project for recovery. A working directory can contain data from older revisions, including material you later removed. A fresh export contains only the current design.
- **Return to one file.** Preview `Disable world partitioning`. The formatted single-file design must fit within 16 MiB. If it exceeds the limit, Grove rejects the write and leaves the existing manifest in place.

## What changes after an edit

The editor validates the complete set of records and references. Global tables and the routing index occupy catalog pages. The full prop definitions occupy separate pages grouped by zone and square on the X/Z plane. Changing one object's color regenerates the affected page and its index information. Moving it across a boundary can change both its old and new groups. A new partition size or page budget can regroup many records.

The full workspace holds the complete editable design. The [focused workspace](FOCUSED_EDITING.md) keeps a shared index and a local selection. Its [writer](PAGE_WRITER.md) checks each page in turn. Each partitioned entry in the 24-step undo and redo history keeps only the compact manifest. Grove reconstructs the requested snapshot from its immutable files when you undo or redo. A missing historical page blocks that step without moving the history pointer. Single-file history retains the original in-memory behavior.

A partitioned revision may span up to 128 MiB of serialized data counting the manifest, catalog, index and full records, with at most 65,536 page references. The manifest and every page must individually fit within 16 MiB. An indivisible record may exceed the selected page budget. The budget is a grouping target. It does not split a record. The runtime cache is a separate setting.

## Interrupted writes and recovery

Grove checks the current root revision and every referenced page before committing an edit. It writes and verifies new page content first. A temporary root is read back, the previous root is copied to the backup, and the new root replaces the current one by a rename within the same directory. Writers coordinate through a short-lived directory ending in `.grove-write`. These checks cover stale editing sessions and interrupted staging. They cannot guarantee filesystem durability after a physical power cut.

| Symptom | Next step |
| --- | --- |
| Another editor changed the project | Reload from disk. Rebuild the preview against the new revision. |
| A file is missing, the size changed or a checksum failed | Restore the matching page from the same revision of your archive. A fresh copy of the JSON alone cannot repair missing pages. |
| A root is damaged or missing | Reload from disk, choose **Project → Restore last backup**, review the backup and choose **Apply**. Recovery checks both revisions again. It retains the good backup and clears history. |
| Both roots need the same missing page | Restore that page from version control or a separate archive. |
| The writer lock persists after an interrupted process | Close every Grove writer for the project and confirm that no save is in progress before removing the empty `.grove-write` directory. |

Grove retains older page files so prior manifests, undo history and running games can still use them. Historical and interrupted writes can therefore increase disk use beyond the current revision's size limit. To produce a compact copy, export to a new directory and verify it separately. Keep old directories intact while another session or backup relies on them.

Run `python3 tools/verify.py --only partition_store_test` from the project directory to reproduce the storage, interruption, recovery, stale-writer and pack-content checks.
