# Share a desktop game

1. Apply pending edits. If you are in Focused editor, return to **Project -> Full editor** first.
2. Choose **Project -> Build standalone game...** (with no AI connected, you can also enter `Build a standalone game.` and click **Preview**).
3. Pick a parent folder outside the Grove project. Grove creates a new folder named `<Title>-<OS>-<Arch>`. If a folder with that name already exists, move the older build or pick a different parent folder.
4. Launch the exported game and test it, then share the entire new folder. Keep executable permissions when zipping or archiving. Players need compatible hardware, OS, and graphics drivers; they need no Grove, Godot install, AI model, or internet connection.

| Build host | Launch file | Game data path |
| --- | --- | --- |
| Linux | `Game` or `./Game` | `Game.pck` beside `Game` |
| Windows | `Game.exe` | `Game.pck` beside `Game.exe` |
| macOS | `Game.app` | `Game.app/Contents/Resources/Game.pck` |

Build on the target operating system using the matching desktop template; CPU architecture matches the running editor. This exporter creates a portable desktop folder for that platform. It does not create installers, cross-compile across operating systems, upload to stores, or export mobile or browser builds.

In the exported game, press **Esc** for the menu, **F5** to save, and **F9** to load. Player saves live under `GroveGames/<title hash>` inside the player's user-data directory. Two games with the same title share one save folder; changing the title selects a separate folder.

## Before sharing a build

- Test the exported folder on the target platform. Use an archive format that keeps execute permissions on Linux and macOS (on Linux, run `chmod +x Game` if extraction drops the execute bit).
- Ship `LICENSE`, `THIRD_PARTY_NOTICES.txt`, `PLAY.txt`, and `ASSET_CREDITS.txt` inside the folder. `ASSET_CREDITS.txt` lists attributions recorded for imported meshes and materials. Verify license terms for any art, voices, audio, fonts, or content you supply and include required notices.
- macOS exports use local ad hoc signing with `/usr/bin/codesign` (no Developer ID signature or notarization). Windows exports are unsigned. Public releases can require platform signing and packaging; see Godot's [macOS](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_macos.html) and [Windows](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_windows.html) export docs.
- `Game.pck` includes gameplay data, referenced partition pages, runtime scripts, the graph validator, generated settings, notices, and baked assets. Project memory, lore notes, theme notes, component tests, model configs, credentials, undo history, and backups stay out of the export. Text placed in public fields (such as signs or dialogue) ships inside the pack, and anyone can inspect a `.pck` archive.
- Voice-enabled games need generated recordings before export. Run **Project -> Prepare voices** first. Missing audio stops the build; players need no speech tools.

## For developers

Packaged desktop bundles include the official Godot **4.8-stable** release player for the host platform. A source checkout can supply the release template binary in one of three locations (checked in order):

1. `GROVE_TEMPLATES` environment variable pointing to an absolute directory containing the raw template binary.
2. A `Templates` directory beside the Grove project folder.
3. `Grove Studio/CP10/Templates` inside Godot's `OS.get_data_dir()`.

Grove verifies the copied player binary against pinned SHA-256 digests and stops on missing or altered files. Download the [Godot 4.8-stable export templates archive](https://github.com/godotengine/godot/releases/tag/4.8-stable) and check it against `SHA512-SUMS.txt`.

| Host | File inside `Godot_v4.8-stable_export_templates.tpz` |
| --- | --- |
| Linux | `templates/linux_release.x86_64` or `templates/linux_release.arm64` |
| Windows | `templates/windows_release_x86_64.exe` or `templates/windows_release_arm64.exe` |
| macOS | Inside `templates/macos.zip`: `macos_template.app/Contents/MacOS/godot_macos_release.arm64` or `godot_macos_release.x86_64` |

Keep the unmodified file and its exact basename. Grove stages files into a temporary directory, verifies the player digest, signs on macOS, and renames the directory on success. Errors leave existing builds untouched.

To build from the command line, run from the project directory with an existing absolute parent directory and an optional absolute path to a Grove JSON world (omitting the second path exports the project's current saved world):

```sh
godot --headless --script tools/standalone.gd -- "/absolute/output" "/absolute/game.json"
godot --headless --fixed-fps 60 --script tests/standalone_test.gd
```

`tests/standalone_test.gd` tests folder validation, stale edits, corrupt templates, overwrite guards, pack privacy, and asset credits. If a native template is available, it runs the real template; on Linux it boots the release binary and checks scene load.

To export game data alone, choose **Project -> Build playable pack...** to build a `.pck` file that runs with a matching Godot 4.8 binary (`godot --main-pack "YourGame.pck"`), and include `LICENSE` and `THIRD_PARTY_NOTICES.txt`. See [Godot exports](https://docs.godotengine.org/en/stable/tutorials/export/exporting_projects.html), [Linux distribution](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_linux.html), and [license compliance](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html).
