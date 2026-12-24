# Install Grove Studio desktop bundles

Pick the archive for the computer where you build and test games. Each bundle contains the Godot 4.8 editor, a matching desktop game player, Grove, and a starter project. Installation, offline commands, Play, and local desktop export work with no internet connection. AI models are optional and configured inside **AI setup**.

| Computer | Archive | Launcher after extracting |
| --- | --- | --- |
| Windows x64 | `Grove-Studio-CP10-Windows.zip` | `Open Grove Studio.cmd` |
| Mac (Apple silicon) | `Grove-Studio-CP10-Mac-Apple-Silicon.zip` | `Open Grove Studio.command` |
| Mac (Intel) | `Grove-Studio-CP10-Mac-Intel.zip` | `Open Grove Studio.command` |
| Linux x86-64 | `Grove-Studio-CP10-Linux.zip` | `Open Grove Studio.sh` |

On macOS, **Apple menu -> About This Mac** lists the chip or processor; the two Mac packages ship separate Godot builds. Leave about 1 GB of free space for extraction and installation, plus room for your projects, saves, and exports.

1. Download from a source you trust and verify any published archive hash. Extract the whole ZIP to a local drive, keeping the launcher next to the `Files` folder.
2. Run the launcher (Linux file managers may prompt **Run** or **Run in Terminal**). First launch copies and verifies your editable project inside your personal data directory without administrator privileges. Keep the terminal window open while it starts.
3. On Linux, Grove opens on **Games**: choose **Project -> Built-in world and tools**, then **Project -> Help -> Welcome guide**. On Windows and macOS, the guide opens by itself. In the [Welcome guide](WELCOME.md), click **Preview scene** to try Firefly Grove without saving, or click **Open empty scene** to go to the editor.
4. With no AI connected, enter `Add a gold lantern named Beacon at (0, 0).` in the prompt box, click **Preview**, then **Apply**, then **Play**. See [Place and edit objects](ROOMS.md) and [Offline commands](PHRASES.md) next.

Use the **Grove Studio CP10** desktop shortcut (or Linux applications menu entry) to reopen Grove later. If system policy blocks desktop shortcuts, run the original launcher again; it opens the same personal project.

## Your files

Choose **Project -> Show project folder** inside Studio to open your editable copy. Default paths:

| Platform | Project directory |
| --- | --- |
| Windows | `%APPDATA%\Grove Studio\CP10\Project` |
| macOS | `~/Library/Application Support/Grove Studio/CP10/Project` |
| Linux | `~/.local/share/Grove Studio/CP10/Project` or `$XDG_DATA_HOME/Grove Studio/CP10/Project` |

Keep `Engine` and `Templates` next to `Project`. Once the personal copy and shortcut work, you can move or delete the extracted download archive. Exported standalone games bundle their own player binary and game data; send players the entire exported folder.

- **Back up a project**: close the editor and copy the whole `Project` folder (including `world/` and any `.parts` directories) plus external assets to another drive. See [Support](../SUPPORT.md) before sharing bug reports.
- **Preserve existing work**: rerunning the launcher opens your existing project without overwriting it. If an unrelated folder occupies the destination path, move it yourself before retrying. The launcher does not perform in-place upgrades.
- **Remove or reinstall**: back up your work, close Studio, and move the `CP10` folder aside. Remove any created shortcuts (and `applications/grove-studio-cp10.desktop` on Linux), then run the launcher again. Player saves and editor preferences live in separate user-data paths.

## If the launcher will not open

The launch scripts are unsigned, so Windows SmartScreen or macOS Gatekeeper may ask for confirmation or block them. Follow your system security policy without turning off OS protections. If policy allows approved binaries only, copy `Files/Project` and `Files/Templates` to a new writable folder, open `Files/Project/project.godot` in an approved Godot 4.8 editor, and select **Grove**.

- On Linux, extract with `unzip` to keep executable permissions, or run `sh "./Open Grove Studio.sh"` from a drive that allows execution.
- If the launcher reports a checksum mismatch, download a fresh archive. Its internal manifest catches file corruption; it cannot prove who published the archive.
- Desktop shortcut creation is optional (Windows uses Windows Script Host via PowerShell). If blocked, keep launching from the extracted script.
- A failed install can leave an incomplete `.install-...` directory beside `CP10`. Check available disk space and permissions before retrying.

Desktop bundles omit test suites, historical recordings, benchmark scenes, the optional `Studio.zip` asset library, and prebuilt games. Some developer docs reference files present only in the full source repository. [Licenses and third-party notices](LICENSING.md) ship with each bundle.

## Rebuild packages from source

Use a clean source tree and Python 3.10 or newer. Download the target Godot 4.8 editor ZIPs and `Godot_v4.8-stable_export_templates.tpz` from the [Godot 4.8 release](https://github.com/godotengine/godot/releases/tag/4.8-stable) and verify their published checksums. Put editor ZIPs in an `editors` directory and extract the unmodified player binaries into `templates`:

| Target | Editor ZIP suffix after `Godot_v4.8-stable_` | Player filename |
| --- | --- | --- |
| Linux | `linux.x86_64.zip` | `linux_release.x86_64` |
| Windows | `win64.exe.zip` | `windows_release_x86_64.exe` |
| Mac arm64 | `macos.arm64.zip` | `godot_macos_release.arm64` |
| Mac Intel | `macos.x86_64.zip` | `godot_macos_release.x86_64` |

Extract the macOS player binaries from `templates/macos.zip` using their exact filenames. The packager checks editor and player SHA-256 hashes, refuses to overwrite existing archives, and verifies each ZIP after creation:

```sh
python3 packaging/studio.py --editors ../editors --templates ../templates --output ../release
```

Add `--host Linux` to build the Linux package alone. On Linux, run this check against the built archive (uses a temporary profile, tests repeat launches, file preservation, corruption checks, headless Studio boot, and standalone export):

```sh
python3 packaging/check_linux.py ../release/Grove-Studio-CP10-Linux.zip
```

Archive and binary checks run on Linux; Windows and macOS launch scripts, desktop shortcuts, OS trust prompts, and native exports require manual testing on those operating systems.
