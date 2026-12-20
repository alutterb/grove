# Share a desktop game

1. Apply your changes. If you are editing a single partition, return to the full editor.
2. In **English**, enter **Build a standalone game.** You can also use **Project → Build standalone game…**.
3. Pick a parent folder outside the Grove project. Grove creates a new folder named for the title, operating system and processor. If that name already exists, move the older build or choose a different parent.
4. Open the game and test it, then send the **entire new folder**. Preserve permissions when archiving. A player needs compatible hardware, operating system and graphics drivers. Grove, a separate Godot installation, model access and internet access are unnecessary for playback.

| Build host | Open | Where the game data lives |
| --- | --- | --- |
| Linux | `Game` or `./Game` in the folder | `Game.pck` beside the player |
| Windows | `Game.exe` | `Game.pck` beside the player |
| macOS | `Game.app` | `Game.app/Contents/Resources/Game.pck` |

Build on the target system with the matching Studio package. Processor architecture follows the running editor. This command produces a portable folder for that desktop. It does not install the game, cross-compile, publish to a store or produce a mobile or browser version.

Press **Esc** to open the menu. **F5** saves and **F9** loads. Saves go under `GroveGames/<title hash>` in the player's user-data directory. Two games with identical titles share that location. Changing the title selects a different location.

## Before sending a build

- Test the exported copy on the target machine. Use an archive that preserves executable permissions on Linux and macOS. On Linux, if your own extracted copy lost execute permission, use `chmod +x Game` in the game folder.
- Keep `LICENSE` and `THIRD_PARTY_NOTICES.txt` with the game. `ASSET_CREDITS.txt` lists credits recorded for imported meshes and materials. Check the actual terms for art, voices, recordings, fonts and any other content you supply. Add required credits or notices before distributing.
- The macOS build uses local ad hoc signing with `/usr/bin/codesign`. It has no Developer ID signature or notarization. Windows builds are unsigned. Public distribution may require additional signing, testing and platform-specific packaging. See Godot's guides for [macOS](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_macos.html) and [Windows](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_windows.html).
- The pack contains gameplay data, its referenced pages, runtime scripts, the runtime graph validator, generated settings, notices and applicable baked assets. Authoring memory, lore notes, theme instructions, component tests, model settings, credentials, history, backups and other project files are excluded from the build. Content put into public game fields such as signs or dialogue will ship. PCK is an archive and can be inspected.
- A voice-enabled project must have the required recordings or the tools to generate them on the build computer. Use **Prepare voices** before building. An unavailable recording can stop export. Voice-generation tools are unnecessary on the player's computer.

## For developers

The public desktop bundles provide an official Godot **4.8-stable** release template for the host. The player binary is separate from the editor. A source checkout can use an existing installation. The exporter checks these locations in order.

1. An explicit `GROVE_TEMPLATES` override, an absolute directory containing the raw template binaries.
2. `Templates` beside the Grove project directory.
3. `Grove Studio/CP10/Templates` inside Godot's `OS.get_data_dir()`.

A configured override or existing adjacent folder takes precedence. A missing or modified template fails the build. Restore the matching template from the Studio distribution or the [official 4.8-stable export archive](https://github.com/godotengine/godot/releases/tag/4.8-stable). Verify the download using the published `SHA512-SUMS.txt`. The exporter verifies the copied player against pinned SHA-256 values before publishing.

| Host | File inside `Godot_v4.8-stable_export_templates.tpz` |
| --- | --- |
| Linux | `templates/linux_release.x86_64` or `templates/linux_release.arm64` |
| Windows | `templates/windows_release_x86_64.exe` or `templates/windows_release_arm64.exe` |
| macOS | Inside `templates/macos.zip`, use `macos_template.app/Contents/MacOS/godot_macos_release.arm64` or `godot_macos_release.x86_64` |

Use the unmodified file with its original basename. The archive contains other platforms and debug builds that Grove does not require. The exporter writes to a new staging folder, verifies the copied player, signs locally on macOS, then renames the folder. Failures leave existing builds untouched.

For a command-line build, start in the project directory. Pass an existing absolute parent directory and optionally an absolute path to a saved Grove JSON game. Without the last argument, the project’s current saved world is used.

```sh
godot --headless --script tools/standalone.gd -- "/absolute/output" "/absolute/game.json"
godot --headless --fixed-fps 60 --script tests/standalone_test.gd
```

The test exercises folder selection, stale edits, corrupt templates, overwrite protection, runtime pack privacy and material credits. It uses a real native template when one is available and explicitly reports when only the underlying pack can be tested. On Linux it also starts the release binary and checks the runtime scene loads.

For distributing data alone, **Build playable pack…** produces a `.pck` that requires a separate compatible Godot executable. Ship the license and notice files alongside it. See [Godot exports](https://docs.godotengine.org/en/stable/tutorials/export/exporting_projects.html), [Linux distribution](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_linux.html) and [license guidance](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html).
