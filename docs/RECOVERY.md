# Backups and recovery

Open **Project → Backups and recovery** in the full editor, or enter `Show my backups.` in English and choose **Preview**. You can reach the same screen if a project fails to open. Close any pending proposal before restoring.

## Restore an earlier version

1. Find the world by title and UTC time. Each row shows the reason Grove kept it, the saved checks and a short revision ID. Revisions can repeat when only checks change.
2. Choose **Review**. Read the confirmation. **Cancel** and **Esc** leave your project unchanged.
3. Choose **Restore version**. Grove checks the snapshot again and verifies the whole design before replacing the current world. A working project is backed up first. Restoring clears the editor's Undo and Redo history.
4. Run **Project → Game checks** and **Play**. To return to the version you just replaced, review the newest **Before restore** entry.

The selected version includes `checks.txt` exactly as it existed, including whether the file existed at all. Choosing a version with no checks removes a newer checks file after confirmation. Restoring a legacy `.bak` leaves checks as they are.

## Bring a CP09 project forward

CP10 reads CP09 world version 1 and its partitioned form directly. Opening a project does not convert it or write a backup. Keep a separate copy of your original project folder.

- In a spare CP10 project, use **Project → Import world or browser Grove JSON**. Pick the CP09 `game.json` with its matching `game.json.parts` folder alongside it when partitioned. Review the proposed replacement before choosing **Apply** or **Use copy**.
- Import selects a world. Its checks are separate. Copy your old English checks into **Project → Game checks**, run them and choose **Save checks**. In focused editing, select **Project → Full editor** first.
- For a direct file transfer, close both editors and copy the world, its matching pages and `checks.txt` together into the new project's `world` folder. Keep imported asset files at their original project-relative paths. Retain `game.json.bak` for the last CP09 revision. If present, `game.json.grove-backups` carries this editor's recovery history.
- The status line reports whether a conversion is required and whether an approved migration chain reaches this revision. An unsupported version or damaged manifest cannot be applied as an ordinary project edit. When a current file cannot be read, Grove offers verified earlier versions, with the CP09 `.bak` as a fallback.

**Player saves are separate.** A matching project format alone does not make older player progress compatible with edited gameplay. See [save migration](MIGRATION.md) to approve a compatible change. Recovery restores the selected world's own approval chain. It does not rewrite player slots or silently approve an upgrade.

## After an interrupted write

1. Close other Grove editors using the same world. A live writer blocks recovery. Choose **Refresh** if the other editor just finished.
2. Choose **Review interruption**, then **Finish recovery**. A CP09 lock can lack owner information, so confirm that no other editor is still writing. Uncommitted root or legacy backup staging files are moved aside as `interrupted-*.raw`. These are diagnostic files.
3. Grove uses the committed root revision to finish or roll back any pending checks update. If that file changed independently, recovery stops and preserves the edit. Keep a copy of the world, checks, backup folder and `.grove-write` directory before investigating. An unfamiliar file in the lock directory also stops cleanup.
4. If the current project remains unreadable, choose a verified earlier version. A CP10 backup contains all referenced pages, so it can repair a missing `.parts` folder or a damaged page shared by both the live world and a legacy backup.

If an edit reports a backup failure, inspect available space, write access and the adjacent checks file. Grove expects readable UTF-8 checks of at most 16 KiB. Preserve a copy before repairing an unreadable file. Damaged backups stay marked and unavailable for restore.

## What is protected

Before a world edit, Undo, Redo, focused replacement or checks save, Grove records the previous state in `game.json.grove-backups` beside the active file. Five verified versions are kept. Each includes the exact root, all unique referenced pages and the checks file if present. The backup is reopened and verified before the pending edit publishes its root. A damaged record does not displace a usable one. The legacy `game.json.bak` stores only the previous world root and relies on the live page folder.

The five copies can take roughly five times the saved design's size. Large writes and restores include time to read and verify the project data. Unfinished drafts, damaged records and retired live partition pages can occupy additional space. These backups live on the same drive. Keep a separate copy of the complete project for drive failure, imported files, voice recordings, editor configuration and other assets outside the saved design.

## Verification

Run the following from the project directory with Godot 4.8. Both tests use private temporary worlds.

```sh
godot --headless --script tests/recovery_test.gd
godot --headless --script tests/recovery_studio_test.gd
```

The first test covers flat and partitioned projects, CP09 imports, interrupted transactions, corrupt files, stale writers, saved checks and migration status. The second opens the editor, cancels a review, confirms a restore and reopens with a damaged root. The interruption tests construct on-disk states on both sides of publication. They do not simulate hardware failure.
