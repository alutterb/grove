# What happens when you apply a focused edit

Selecting an object and previewing a change can use its local data. **Apply** has a broader job. Grove checks the previous revision, verifies world references and calculates the exact save identity used by the full editor. A damaged distant page blocks publication even if the edit would have removed it.

## Why a small edit can still take time

An existing save identifies its world by the ordered contents of the design. The same set of objects might be partitioned into a hundred different layouts. Their physical page order therefore cannot determine that identity.

1. Grove checks the manifest against the reviewed revision, opens the shared data and index, and checks the format and record IDs of the old and proposed graphs.
2. The [writer](../addons/grove/page_writer.gd) reads each source object page once. It verifies the page digest, checks the ID and scene source of every full record and compares it with its index entry.
3. It writes the normalized records to a temporary file and notes the position of each ID. It can now read records in the order used for save compatibility, even when adjacent IDs live in different parts of the world. It checks the original fingerprint before computing the proposed one. The temporary file is released when verification ends.
4. It rebuilds pages for the cells an edit touches. Moving an object affects the old and new cells. Changing a record's length can shift later page boundaries in the same cell. Pages with unchanged contents keep their original addresses, including unchanged index pages. Characters and enemies live in shared tables, so editing one rewrites only the changed pages of its table and no object pages.
5. The [transaction layer](../addons/grove/focus_store.gd) uses the same publication lock as the full editor. It checks the revision and audits the current files again, writes new immutable pages, preserves the previous root and switches the manifest. This final integrity pass adds disk traffic beyond the compiler's counters.

Allow temporary disk space roughly equal to the encoded object data. The temporary file contains design content. The writer requires writable temporary storage. A normal return or validation failure removes that file. A process or operating-system crash may interrupt cleanup.

## Interpreting the counters

| Counter | What it measures |
| --- | --- |
| `payload_reads` and `payload_bytes` | Input object pages and encoded bytes read by the compiler. Excludes the index, temporary file, output and publication audit. |
| `peak_pages` | Maximum simultaneously decoded source object pages in the compiler. One for a nonempty project, zero for an empty one. |
| `peak_page_bytes` | Encoded size of the largest input object page. |
| `scratch_bytes` | Length of the temporary record file. |
| `affected_cells` | Number of distinct source and destination squares touched, including newly occupied and emptied ones. |
| `reused_payload_pages` and `written_payload_pages` | Counts of object pages in the result whose content already existed in the previous revision or needs staging. Excludes catalog and index pages. |

The writer does **not** measure total memory with these counters. Shared definitions, the compact graph, record offsets, changed objects, buffered output, updated index and changed page bytes all use additional memory. A large batch or densely populated cell can produce substantial staged output. The editor's own display and page cache have separate costs.

## Reproduce the checks

From the project folder run `python3 tools/verify.py --only page_writer_test`. The [test](../tests/page_writer_test.gd) compares focused saves to full rebuilds, including exact manifest bytes, the changed page set, content after reopening and runtime save identity. It exercises a Unicode archive spanning several source pages in one cell, interleaved IDs, a mesh, a portal, relocation, addition, deletion and empty worlds. It also checks stale, malformed and damaged data. Every test uses disposable files.
