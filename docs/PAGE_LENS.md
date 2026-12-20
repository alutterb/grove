# Browsing a partitioned project

A focused editor session opens a checked catalog. The catalog describes zones, global game systems and a compact routing record for each prop. Full object pages stay on disk until a selection or the local 3D preview requests them. The focused editor and the game use separate caches.

## Find an object

The browser matches each prop's name, ID and kind without opening any detailed pages. You can type a display name, an ID such as `gauge_047_00`, a qualified ID such as `props.gauge_047_00` or a phrase such as `Gauge 047 00`. A kind like `lantern` also accepts `lanterns`. Exact IDs rank first, followed by exact names, prefixes and other matches. Stable ID order resolves ties. Searching for a phrase inside a note or for a finish requires access to the full record and falls outside this index.

The neighborhood lookup uses an X/Z circle inside one zone. Distance is measured from each object's origin. Two objects at the same distance are ordered by ID. The editor can look across cell boundaries, including negative coordinates and several pages in the same square.

## What the counters measure

| Counter | Interpretation |
| --- | --- |
| Manifest and catalog bytes | Encoded size of the current root and its shared pages, including the index. The editor can read the root repeatedly to guard against competing edits. |
| Objects, total pages | Indexed prop count and available full object pages. |
| Capacity, resident, peak | The configured editor page budget, current cached pages and highest number cached during this session. Shrinking the budget evicts old entries immediately. The historical peak is retained. |
| Reads, hits, evictions | Payload load attempts, requests served by a cached page and replacements due to capacity. Explicit cache clearing does not count as an eviction. |
| Bytes read | Encoded sizes successfully loaded from full object pages, including rereads. |
| Bytes, peak bytes | Current and peak encoded data represented by resident pages. Neither measures heap memory. |
| Revision checks, failures | Root revision comparisons and failed fetches. |

The full records currently rendered or held by a pending proposal can outlive a cache eviction. Decoded dictionaries, the index, the catalog, a read in progress, meshes, textures and the engine consume additional memory. Opening a fresh revision resets counters. Pure browser searches leave payload counters unchanged. Selecting a result can request several pages to draw the surrounding area.

## Integrity and recovery

The editor checks the manifest and validates the compact graph on open. A missing distant page can stay undiscovered until it is requested or the project is checked for publication. Each newly loaded page must pass its length, checksum, count, record schema and index checks, including neighboring records. The batch reader groups up to 1,024 requested IDs by page, verifies the revision before and after the batch and preserves the original result order. The editor returns a detached copy so that preview changes cannot mutate an indexed or cached record.

Pages belong to immutable revisions. The editor checks timestamps and lengths when reusing a cached page. Filesystem timestamps can have coarse resolution. A same-length external rewrite during the same timestamp interval can remain invisible to a cache hit. Reload a project after restoring its files. Publishing independently checks the referenced page files. A changed root invalidates cached pages and blocks an old selection from reading a different revision.

Run `python3 tools/verify.py --only page_lens_test` in the project to reproduce the browser, selection, cache and damage checks. See [the storage guide](PARTITION_STORE.md) for recovery and [the runtime cache](PAGE_CACHE.md) for what happens during play.
