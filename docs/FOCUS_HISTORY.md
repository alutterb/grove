# Apply, undo and copy focused edits

Focused editing works on [partitioned worlds](WORLD_PARTITIONING.md). Its object list comes from the shared index. Selecting an object reads its full record from disk. A proposal keeps the actual changes separately, so a distant object’s lightweight index entry can never replace its detailed record during a save.

## Try an edit in Weather Archive

Open a working copy of Weather Archive and switch to focused editing. Enter this request in English.

```text
Cache 2 editor pages.
Focus on props.gauge_047_00.
Color it red.
```

Review the color change and select **Apply**. Send `Undo.` as a separate instruction to restore the original color. Send `Redo.` to return to red. The editor page budget remains at two throughout. For controls and request limits, see [focused editing in English](FOCUS_LANGUAGE.md).

## What each action does

| Action | What happens on disk |
| --- | --- |
| Select an object or discard a proposal | The saved design stays unchanged. |
| Apply | Grove checks the revision, validates object pages, reuses unchanged files and publishes a new manifest. The previous root becomes the backup. |
| Undo or redo | Grove verifies the requested historical manifest and its referenced pages, then installs that exact manifest. No object pages need rewriting. |
| Apply after undo | The accepted edit starts a new branch and clears the redo list. |
| Reopen a project | The editor starts a fresh history. Published files and the one on-disk backup remain available. |
| Copy a partitioned world | Grove verifies the source revision and transfers only the referenced pages. An existing world can be replaced only against its reviewed revision. |

Up to 24 prior revisions are available in the focused session. Each history entry holds a manifest string. Its size depends on the number of pages. The page directory can grow as edits accumulate because previous snapshots, open games and the backup may still need earlier files. For an independent milestone, copy the current design to a fresh name. Keep the JSON and its matching `.json.parts` directory together.

## Why applying takes longer than selecting

Browsing loads only the records needed by the editor. Applying checks the entire project against the existing gameplay fingerprint. The [writer](PAGE_WRITER.md) scans payload pages one at a time and uses a temporary file to recover object ID order. History restoration also verifies the target revision. A copy checks the full source and then transfers files one at a time. The editor cache setting limits retained browsing pages. Indexes, the displayed scene, pending changes, manifests, temporary validation data and newly encoded pages have separate costs.

A change to an object’s design can affect player save compatibility. Undo and redo restore the authored design. They do not rewind a player’s actions. For a change requiring an explicit save upgrade, use [the migration workflow](MIGRATION.md) in the full editor.

## If a write stops

- **Another editor changed the project.** Reload the current revision and review the edit again.
- **A referenced page is missing or damaged.** Restore its exact bytes from a matching copy. A failed validation leaves the current root and history cursor in place.
- **A destination is occupied.** Choose a new name in an existing directory. Grove protects page directories, unrelated backup files, linked targets and temporary files.
- **The project is busy.** Wait for the other write to finish. The [project recovery guide](PARTITION_STORE.md) covers interrupted writes and surviving lock directories.

Run `python3 tools/verify.py --only focus_store_test` to exercise the history window, branch changes, corruption, competing editors, interrupted writes and copy behavior using disposable projects.
