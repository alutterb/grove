# Edit one object in a large world

In the Grove tab, open **Project → Focused object editor** or enter `Use focused editing.` in English. If your current design is a single file, review and apply the storage conversion first. Your game starts in the same place and uses the same gameplay settings.

**Focus** opens the shared records, the object index and the zone atlas. Each dot comes from the index. A gold dot represents a portal. You can inspect zones, open their cell maps and search the entire project without opening a single object page. The 3D view loads actual objects near the selection, subject to the radius and count you choose.

## A 96-station walkthrough

1. In a fresh project choose **Project → Scale example · Weather Archive**. The preview offers **Use copy** and **Cancel**. Use copy replaces your current design with an independent copy. Export any current work you want to keep before replacing it.
2. Click a station in the **Atlas** to view its **Cells**. Enter `Find gauge 047 00.` and choose **Preview**. The result list searches every zone. With duplicate names, hover for each full ID and location.
3. Enter the following brief and choose **Preview**.

   ```text
   Cache 3 editor pages.
   Set preview radius to 16 meters.
   Preview up to 12 objects.
   Focus on props.gauge_047_00.
   ```

4. The 3D view frames the instrument. Drag to orbit, Shift-drag to pan, and scroll to zoom. Choose **Frame** to center it again. The strip at the bottom reports how many editor pages are currently cached. The preview keeps visible models separately.
5. Enter `Make it a gold lantern named Northlight.` and press **Preview**. Review the name, shape and color. **Discard** abandons the proposal. **Apply** saves it. Northlight retains its object ID and readable chart, so the original goal can still refer to it.
6. Use `Undo.` and `Redo.` to revisit the two saved revisions. Try `Focus on props.gauge_095_00.` then `Focus on Northlight.` to check that the object survived the trip.
7. Choose **Project → Export editable copy** and a fresh JSON filename. Keep the exported JSON and its adjacent pages directory together. Choose **Play** to run your current saved world, or enter `Use full editing.` before building a playable pack.

A new object's **+ Object** button previews a box near the current location. Apply it, then describe the selected object. You can also create it in English in one step. The [object guide](FOCUS_EDITS.md) covers placement relative to a second object, links, materials and deletion.

## Which editor opens

| Action | Behavior |
| --- | --- |
| Open a new empty sky or a small world | The full editor is the initial default. |
| Open a partitioned world at least 4 MiB in encoded size | The focused editor is the initial default. The threshold includes the root, index, shared records and object pages. |
| Change mode, cache, radius, object limit or counter visibility | Grove remembers these preferences locally for the active project path. They stay out of exported games and save identities. |
| Import a partitioned world of at least 4 MiB | Inspect its index before copying it. Cancel leaves the previous workspace in place. The old workspace remains available during import review. |
| Edit one prop, including a building or a portal | Focus loads the selected record, validates a proposal against the index and renders a local object preview. Other objects can be referenced. The proposal can change only one object. |
| Edit actors, game systems, terrain, world storage or multiple objects, approve save migration or build a game pack | Choose **Project → Full editor** or type `Use full editing.` The full editor expands the entire design. If an object proposal is pending, apply or discard it first. |

Use **English** for predictable commands, **Local · Editor** for a model-assisted view instruction and **Local · Object** for a proposal from a game-design specialist. The first option works offline without any setup. Configure the optional local model through [specialists](MODELS.md). Editor controls take effect on the local view. A change to game data always has a separate Apply step.

## What consumes memory

The cache defaults to four decoded pages. A local preview defaults to 24 props within 20 m. These controls are independent of runtime streaming. The page count does not bound all editor memory. The shared tables and index grow with the design. The preview retains the selected object, visible records, generated meshes, materials and rendering resources. A large model can cost more than many small props. `Clear editor cache.` frees cached pages and keeps the current preview.

Apply checks every source page for integrity. The writer decodes one page at a time and uses temporary storage for the canonical records. Changed pages and index data also require space. The operation is synchronous and can pause the editor. Older immutable files remain available for undo, backups and running games. Undo or redo keeps at most 24 revisions. On switching into Focus only contiguous partitioned snapshots transfer. Export your work before converting if you need a separate flat copy.

Storage-only changes preserve the gameplay fingerprint. A content change creates a new revision. If existing saves must continue after a content change, use the full editor's [migration workflow](MIGRATION.md) before applying that edit.

## Evidence and reference

- [English controls and optional local interpretation](FOCUS_LANGUAGE.md)
- [Index, payload cache and integrity checks](PAGE_LENS.md)
- [Page verification and temporary data](PAGE_WRITER.md)
- [Publishing, history and recovery](FOCUS_HISTORY.md)
- [Paired memory and timing results](FOCUS_BENCHMARK.md)
- [Game runtime partition controls](WORLD_PARTITIONING.md)

