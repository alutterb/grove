# Direct the focused editor in English

Use **English** to select an object, choose the size of the 3D preview and describe a change in the same brief. The controls work offline. They apply to the editor view and leave game settings alone. The object change waits for review.

## Try a distant object

In the editable [Weather Archive](PARTITION_SCALE.md), open focused editing. Choose **English**, enter the following lines and click **Preview**.

```text
Cache 3 editor pages.
Set preview radius to 16 meters.
Preview up to 12 objects.
Show editor stats.
Focus on props.gauge_047_00.
Color it amber.
```

Check the instrument, station and proposed color. Choose **Apply** to change the object or **Discard** to leave the game untouched. In your own project, substitute a name or ID from the object list. For example, if a sign is named North Gate, try `Focus on North Gate and color it red.`

## Editor controls

| Purpose | Example | Behavior |
| --- | --- | --- |
| Enter focused editing | `Use focused editing.` | Works with a partitioned design. `Open focused editor.` is another phrasing. |
| Return to full editing | `Use full editing.` | Opens the full design for changes that involve several records, other record types or game settings. |
| Search | `Find lanterns.` | List matching objects, characters and enemies across the project. Use a separate request to choose a result. |
| Select | `Focus on props.gauge_047_00.` | A unique name also works, such as `Select Gauge 047 00.` Use a full ID, such as `actors.mara` or `enemies.drone`, when several records match. |
| Clear selection | `Clear selection.` | Deselect the record. This leaves it in the project. |
| Cache | `Cache 4 editor pages.` | 1–64 decoded object pages. The default is 4. |
| Nearby area | `Set preview radius to 20 meters.` | 1–2,048 whole meters. The default is 20. |
| Object count | `Preview up to 24 objects.` | 1–256 objects. The default is 24. Characters and enemies are not counted. |
| Counters | `Hide editor stats.` | `Show editor stats.` restores the counters. The default is visible. |
| Clear cached data | `Clear editor cache.` | Release cached object pages. Active preview models and the index have separate lifetimes. |
| History | `Undo.` or `Redo.` | Travel between applied design revisions. |

Use each mode change, cache clear or history command on its own. Finish any pending proposal before navigating. The cache, radius, object limit and counters can also be set independently. When several settings appear in one brief, place them before the object edits. An out-of-range value rejects the brief.

Separate instructions with newlines, periods or semicolons. The parser preserves decimals, IDs and dialogue inside double quotation marks. Quote names that contain punctuation or command-like words, as in `Focus on "Paint and Hide".` The brief supports up to 256 instructions and 65,536 characters. A proposal can change one object, character or enemy. Choosing **Find** lists candidates without selecting one for an edit.

### Three different settings

- `Cache 4 editor pages.` controls data available for reuse in the editor. A visible model can retain its record after the corresponding page leaves the cache. The index, global records and graphics also consume memory.
- `Cache 4 world pages.` controls the game’s [runtime page cache](PAGE_CACHE.md). This belongs in the full editor.
- `Set active radius to 2 cells.` controls [gameplay model streaming](LIVING.md). This belongs in the full editor.

## Test the editor view translator

The Focused editor runs recognized view commands offline. The translator tests can also send an instruction to a [local model](MODELS.md). Its `focus` profile in [grove.agents.json](../grove.agents.json) has the sole permission `editor_view`. The request contains your instruction and the permitted view controls. It does not include any world records. The model can suggest one search, selection, cache size, preview radius, object limit or monitor setting. It has no authority to apply an edit, change game settings, switch modes or navigate history.

These requests were checked individually with a local model.

```text
Please let the editor retain just 7 pages in its cache.
I only need to see objects within a distance of 46 meters.
The number of visible objects in my preview should be capped at 19.
Can I see the editor counters while working?
Please locate and select props.gauge_047_00 in the editor.
Search the object index for lanterns.
```

Use one explicit number for a numeric control. The adapter sends changed numbers, missing names and unexpected fields back to the model for correction. If your request has an out-of-range number, uses another distance unit or does not match a view control, you see the message instead. Check the selected ID and view settings, since free-form interpretation can vary. Use the [Focused editor](FOCUSED_EDITING.md) to propose a change to a selected record.

## Reproduce the checks

Run `python3 tools/verify.py --only focus_english_test` to check parsing, quoted text, ranges, role isolation and simulated local replies. With the model bridge running, add `--live writer.gguf artist.gguf` using your loaded filenames. The first model handles all six view requests.
