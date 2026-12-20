# Backups and recovery

Open **Project -> Backups and recovery** in the full editor (or click **Backups** inside **Project -> Help -> Welcome guide**). With no AI connected, you can also enter `Show my backups.` and click **Preview**. The same screen is available if a scene file fails to load. Apply or discard any open preview before restoring.

## Restore an earlier version

1. Locate the snapshot by title and UTC timestamp. Each row lists why Grove saved it, saved checks status, and a short revision ID (revisions repeat when only `checks.txt` changed).
2. Click **Review** and read the confirmation bar. Press **Cancel** or **Esc** to leave the project unchanged.
3. Click **Restore version**. Grove verifies the snapshot and validates the whole scene before replacing the active file. If the current world is readable, Grove saves it first as a **Before restore** snapshot. Restoring clears Undo and Redo history.
4. Run **Project -> Tools -> Game checks** and **Play** to verify the restored project. To switch back to the version you replaced, review the newest **Before restore** row.

Restoring a snapshot also restores `checks.txt` to its state at that snapshot (including removing a newer `checks.txt` if the snapshot had none, after confirmation). Restoring a legacy `.bak` leaves `checks.txt` untouched.

## Bring a CP09 project forward

Grove reads CP09 world version 1 and its partitioned page layout without converting the file on open. Keep a separate backup copy of your original folder first.

- In a spare Grove project, choose **Project -> Import JSON...** and pick the CP09 `game.json` (keep its matching `game.json.parts` folder alongside it for partitioned worlds). Review the diff before clicking **Apply** (or **Use copy** in Focused editor).
- Import brings over the world only. Paste your saved checks into **Project -> Tools -> Game checks**, run them, and click **Save checks** (switch to **Project -> Full editor** first if in Focused editor).
- For a manual copy, close all Godot editors and copy `game.json`, any `game.json.parts` directory, and `checks.txt` into the new project's `world/` folder. Keep imported asset files at their original project-relative paths. Keep `game.json.bak` and any `game.json.grove-backups` directory if you want earlier revisions available.
- The recovery header shows migration status and whether an approved migration chain reaches the current revision. Unreadable or unsupported manifests cannot apply as routine edits; Grove offers verified earlier snapshots (and any CP09 `.bak` fallback) instead.

Player saves stay separate from project backups. Matching file formats do not make older player saves compatible after gameplay edits; see [save migration](MIGRATION.md) to approve compatible upgrades. Recovery restores the snapshot's own approval chain without modifying player save slots.

## Finish an interrupted write

1. Close all other Grove windows using this project; a live writer holds the lock and blocks recovery. Click **Refresh** once other editors close.
2. Click **Review interruption**, then **Finish recovery**. Older CP09 locks can omit owner metadata, so confirm no other editor is writing first. Uncommitted root or staging files move aside as `interrupted-*.raw` diagnostic files.
3. Grove uses the committed root revision to complete or roll back any pending `checks.txt` update. If `checks.txt` changed on its own, recovery stops to preserve your edit. Copy the world, checks, backup folder, and `.grove-write` directory before investigating; unknown files in `.grove-write` also halt cleanup.
4. If the active scene stays unreadable, pick a verified earlier snapshot. Each snapshot stores all referenced partition pages, so it can repair a missing `.parts` folder or a damaged page shared by the active world and a legacy `.bak`.

If saving reports a backup error, check disk space, write permissions, and `checks.txt` (Grove expects readable UTF-8 up to 16 KiB). Damaged snapshots stay marked and disabled.

## What Grove backs up

Before each world edit, Undo, Redo, focused edit, or checks save, Grove writes the prior state to `world/game.json.grove-backups`. Grove keeps five verified snapshots, each containing the root manifest, referenced partition pages, `checks.txt` if present, and copies of the [pinned Godot scenes](FORGE.md#show-a-godot-scene-on-a-prop) the world uses. Grove reopens and verifies each snapshot before publishing the new root, so a failed backup cannot overwrite a working one. Legacy `game.json.bak` stores the prior root alone and depends on the live `.parts` directory.

Five snapshots can use up to five times the scene's size on disk, plus their copies of pinned Godot scenes and space for retired pages or interrupted staging files. These backups live on the same drive as your project; keep separate off-drive copies of the full project folder, imported assets, voice recordings, and `grove.agents.json`.

## Verification

Run these tests from the project root with Godot 4.8 (both use temporary private worlds):

```sh
godot --headless --script tests/recovery_test.gd
godot --headless --script tests/recovery_studio_test.gd
```

`tests/recovery_test.gd` covers flat and partitioned worlds, CP09 imports, interrupted writes, corrupt files, stale locks, saved checks, and migration status. `tests/recovery_studio_test.gd` drives the recovery UI (review, cancel, restore, and reopening a damaged root). Interruption tests simulate on-disk states and do not simulate hardware power loss.
