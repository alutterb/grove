# Install Grove Studio CP10

Choose the ZIP for the computer where you will create and test games. Each includes the standard Godot 4.8 editor, a matching desktop game player, Grove, and a starter project. Installation, the English guide, Play, and local desktop export work offline. Language models are optional and installed separately.

| Computer | Archive | Open after extracting |
| --- | --- | --- |
| Windows x64 | `Grove-Studio-CP10-Windows.zip` | `Open Grove Studio.cmd` |
| Mac with Apple silicon | `Grove-Studio-CP10-Mac-Apple-Silicon.zip` | `Open Grove Studio.command` |
| Mac with an Intel processor | `Grove-Studio-CP10-Mac-Intel.zip` | `Open Grove Studio.command` |
| Linux x86-64 | `Grove-Studio-CP10-Linux.zip` | `Open Grove Studio.sh` |

On a Mac, **Apple menu → About This Mac** shows the chip or processor. The packages use separate Godot builds for the two Mac architectures. Allow about 1 GB of free space for extraction and installation, plus space for your games, saves and builds.

1. Download from a source you trust. Check the published archive hash when available. Extract the **whole ZIP** to a local drive. Keep the launcher next to the `Files` folder.
2. Open the launcher. Linux file managers may offer **Run** or **Run in Terminal**. The first run copies and verifies your editable project in your personal data folder. It needs no administrator account. Keep the window open while it starts.
3. In **Studio guide**, try **Preview scene**. The example stays separate from your project until you choose **Apply & save**. To design your own game, choose **Open empty sky** before previewing.
4. In **English**, try `Add a gold lantern named Beacon at (0, 0).` Choose **Preview**, **Apply**, then **Play**. To explore other commands, open the [Studio guide](CP10-Guide.html) and [English reference](PHRASES.md).

Open the **Grove Studio CP10** desktop shortcut to return. Linux also gets an applications menu entry. If your desktop is disabled, locked down, or a shortcut with that name already exists, use the original launcher. Reopening the ZIP's launcher uses the same personal project.

## Your files

Choose **Project → Show project folder** to find the editable copy. The default folders are below.

| Platform | Project |
| --- | --- |
| Windows | `%APPDATA%\Grove Studio\CP10\Project` |
| macOS | `~/Library/Application Support/Grove Studio/CP10/Project` |
| Linux | `~/.local/share/Grove Studio/CP10/Project` or `$XDG_DATA_HOME/Grove Studio/CP10/Project` |

Keep `Engine` and `Templates` beside `Project`. The installation template inside the extracted archive stays separate. Once the personal copy and shortcut work, you may move the extracted archive elsewhere. A game you export has its own player and data. Give players the complete exported game folder. They do not need Grove or a local model.

- **Back up a project.** Close the editor and copy all of `Project` somewhere safe, including the `world` directory and any `.parts` folders. Preserve any assets you keep elsewhere. See [Support](../SUPPORT.md) before sharing a diagnostic report.
- **Keep an existing project.** Reopening the launcher preserves its contents. An unrelated folder at the destination stops installation. Back it up and move it yourself if you want a fresh copy. This launcher never performs an in-place update.
- **Remove or reinstall.** Back up your work first. Close Studio and move the entire `CP10` folder to a safe location. Remove the shortcuts you created and, on Linux, `applications/grove-studio-cp10.desktop` under the data directory. Rerun the launcher for a fresh installation. Game saves and Grove's user preferences live separately.

## If the launcher does not open

The Grove launch scripts are unsigned. Windows security controls or macOS Gatekeeper may require review or block them. Follow your device's security policy. Do not disable protections. If your system only permits approved applications, you can open the supplied `Files/Project/project.godot` with an approved Godot 4.8 editor and choose **Grove**. First copy `Files/Project` and `Files/Templates` together to a new writable folder so your work stays separate from the archive.

- On Linux, extract the ZIP with `unzip` to preserve executable bits. In the extracted folder you can run `sh "./Open Grove Studio.sh"`. Choose a drive where your user can execute applications.
- If the launcher reports a checksum error, obtain a fresh archive. Its internal manifest detects damaged copies. A manifest packaged alongside a file cannot establish who published it.
- The desktop shortcut is optional. Windows uses the standard Windows Script Host shortcut interface through PowerShell. If policy blocks this step you can run the original launcher again.
- A failed copy may leave an incomplete `.install-…` folder next to `CP10`. Check the launcher's reported path and available space. Each retry uses a fresh temporary folder.

The compact downloads omit test suites, historical recordings, benchmark scenes, the optional `Studio.zip` design library, and prebuilt games. Some developer guides refer to those files in the complete source release. [Licenses and third-party notices](LICENSING.md) travel with the project.

## Rebuild the packages from source

Use a clean release tree and Python 3.10 or later. Download the standard target editor ZIPs and `Godot_v4.8-stable_export_templates.tpz` from the [official Godot 4.8 release](https://github.com/godotengine/godot/releases/tag/4.8-stable). Verify the downloads against that release's checksums. Place editor ZIPs in a separate `editors` folder. Extract the following unchanged player binaries to `templates`.

| Target | Editor ZIP suffix after `Godot_v4.8-stable_` | Player |
| --- | --- | --- |
| Linux | `linux.x86_64.zip` | `linux_release.x86_64` |
| Windows | `win64.exe.zip` | `windows_release_x86_64.exe` |
| Mac arm64 | `macos.arm64.zip` | `godot_macos_release.arm64` |
| Mac Intel | `macos.x86_64.zip` | `godot_macos_release.x86_64` |

The Mac binaries are inside the archive's `macos.zip`. Use their exact filenames. The builder checks editor and player SHA-256 values, refuses existing output files, and checks each ZIP after writing.

```sh
python3 packaging/studio.py --editors ../editors --templates ../templates --output ../release
```

Add `--host Linux` to build only the Linux installation. On Linux, the following test uses a temporary profile, exercises repeat launches, checks file preservation and corruption handling, opens the Studio scene headlessly, and authors and runs a standalone game.

```sh
python3 packaging/check_linux.py ../release/Grove-Studio-CP10-Linux.zip
```

The release test environment runs Linux. The Windows and macOS packages receive archive and binary checks here. Their launch scripts, desktop integration, OS trust prompts and native game exports still need testing on the corresponding operating systems.
