# Focused editor for large partitioned worlds

Open **Project -> Tools -> Focused editor** in Studio (or with no AI connected, enter `Use focused editing.` and click **Preview**). If your scene is still a single file, Grove proposes turning on world partitioning first; click **Apply** to convert storage and enter Focused editor. Your start position and gameplay settings stay unchanged.

Focused editor opens the shared tables, object index, and zone **Atlas** without loading object pages (gold dots mark portals). You can browse zones, inspect cell grids, and search across the whole project before loading any object page. The **3D** view loads objects near your selection within the preview radius and object cap you configure.

## Walkthrough on Weather Archive

1. In a spare project, choose **Project -> Import JSON...** and open `weather-trial/Weather-Archive.json`. Because that partitioned world exceeds 4 MiB, Grove opens it in Focused editor import review with **Use copy** and **Cancel**. Export any work you want to keep before clicking **Use copy**.
2. Click a station in **Atlas** to inspect its **Cells**. Enter `Find gauge 047 00.` and click **Preview** to search across all zones. Hover over a match in **OBJECTS** to see its full ID and zone.
3. Paste these view commands and click **Preview**:

   ```text
   Cache 3 editor pages.
   Set preview radius to 16 meters.
   Preview up to 12 objects.
   Focus on props.gauge_047_00.
   ```

4. The **3D** view frames the object. Drag to orbit, Shift-drag to pan, scroll to zoom, and click **Frame** to center the selection. The bottom bar tracks cached editor pages, reads, and evictions.
5. Enter `Make it a gold lantern named Northlight.` and click **Preview**. Inspect the diff, then click **Apply** to save or **Discard** to cancel. Northlight keeps its object ID and data, so existing goals still point to it.
6. Use `Undo.` and `Redo.` (or the **Undo** / **Redo** buttons) to step through revisions. Enter `Focus on props.gauge_095_00.` and then `Focus on Northlight.` to verify the saved change.
7. Choose **Project -> Export editable copy…** to save a copy to a new JSON path (keep the exported JSON and its `.parts` folder together). Click **Play** to test, or choose **Project -> Full editor** (or enter `Use full editing.`) before building a standalone game or playable pack.

Clicking **+ Object** in Focused editor previews a new box near your current focus; click **Apply** to save it, then describe edits. See [focused object edits](FOCUS_EDITS.md) for relative placement, links, materials, and removal.

## When each editor opens

| Situation | Behavior |
| --- | --- |
| New empty scene or small world | Opens in the full editor by default. |
| Partitioned world of at least 4 MiB encoded size | Opens in Focused editor by default (threshold counts root, index, shared records, and pages). |
| Local view preferences (mode, cache, radius, limit, stats) | Saved per project path in `user://grove-focus.cfg` and excluded from exports and save identities. |
| Importing a partitioned world of at least 4 MiB | Opens in Focused editor preview; **Cancel** leaves your existing workspace untouched. |
| Editing one object (including a building or portal), character, or enemy | Focused editor loads the selected record, validates against the index, previews nearby records, and edits that one record. |
| Editing rooms, terrain, systems, storage, save migration, or exporting standalone builds | Choose **Project -> Full editor** or enter `Use full editing.` Apply or discard any pending preview first. |

## AI providers in Focused editor

View, search, cache, and mode commands run offline. Focused editor works with every connected provider: ChatGPT, Claude, Gemini, Ollama, the GGUF bridge, or `grove.agents.json` defaults. Edits (and preview pictures, when enabled in **AI setup**) go to the connected provider. With no provider connected, edits use offline commands.

**Project -> AI setup** and the **AI setup** button (plus **Manage usage** for ChatGPT) are available directly inside Focused editor. Choose **Project -> Open specialist configuration** to edit `grove.agents.json`.

As a model works on an edit, the prompt bar shows the live **Thinking**, **Steps**, and **Edits** summary. You can read the problems sent back for correction or click **Cancel**. Once the preview opens, click **Revise** beside **Discard** and **Apply** to send a follow-up change before saving.

Models in Focused editor can look up records (find and read). When **Send preview pictures to the model** is enabled, they also receive bounded preview pictures: close-ups, surroundings, and requested views. GGUF and other text-only models continue text-only.

### Several focused edits at once

You can keep browsing and submit edits on other records while earlier jobs run. The **Jobs** strip above the prompt box lets you **Watch**, **Stop**, **Review**, **Discard**, or **Retry** each job. Ready jobs stay in memory until you apply them.

If another edit changes the same record while a job runs, Grove sends that job back to redo on the current state. After two consecutive clashes it stops and shows both the saved and proposed versions. A job that hits a temporary provider rate limit waits and tries again by itself while the others carry on.

Set concurrency in **AI setup** (default 3). A local GGUF model runs one job at a time and queues the rest.

## Memory and storage behavior

The editor cache defaults to 4 decoded pages, and the local 3D preview defaults to 24 props within 20 m (separate from runtime streaming). Characters and enemies within the radius also appear and do not count toward the object cap. Shared tables, the index, loaded meshes, materials, and rendering buffers consume memory outside the page cache. Run `Clear editor cache.` to drop cached pages while keeping the current preview.

**Apply** verifies source pages, writes changed pages and index data via temporary storage, and can pause the editor on large scenes. Immutable older pages remain available for Undo (up to 24 revisions), backups, and running games. Switching into Focused editor carries contiguous partitioned history snapshots only.

Storage-only layout changes preserve save compatibility; content edits create a new revision. Use **Project -> Full editor** and [save migration](MIGRATION.md) if existing player saves must carry across a content change.

## Further reading

- [Focused editor commands and local model translation](FOCUS_LANGUAGE.md)
- [Index, page cache, and integrity checks](PAGE_LENS.md)
- [Page writer and atomic commits](PAGE_WRITER.md)
- [History and recovery in Focused editor](FOCUS_HISTORY.md)
- [Memory and timing benchmarks](FOCUS_BENCHMARK.md)
- [Runtime world partitioning](WORLD_PARTITIONING.md)
