# Welcome guide

Open **Project -> Help -> Welcome guide** in the built-in world. On Linux, Grove opens on **Games**; choose **Project -> Built-in world and tools** there first. With no AI connected, you can also enter `Show the guide.` and click **Preview**.

On Windows and macOS, on a fresh install with an untouched empty scene, Grove opens this guide once on first launch. The preview marked **Example** runs in its own viewport without changing your project. Click **Show empty scene** to compare it with your blank world, or click **Open empty scene** to go to the editor and start from scratch with **+ Object**.

If your project already contains a scene, the guide opens on your saved work so you can play or edit it without loading Firefly Grove. Use a separate clean copy of Grove to run the starter tutorial from an empty scene.

## 1. Create a scene and goal

The guide runs offline with no account, model, or download. Start with these editable lines:

```text
Name the game Firefly Grove.
Set the style of Main to oasis.
Set the mood to cozy.
Add a pink tree named Blossom at (-3, -2).
Add a teal tree named Fern at (3, -3).
Add a teal lantern named Beacon at (0, 0).
Add a goal named First light: use Beacon.
```

Click **Cozy**, **Noir**, or **Dreamlike** to rewrite the mood line and preview lighting changes. Click **Reset text** to restore the starter lines. Click **Preview scene** to build a preview of your full request.

- **Apply & save** writes the preview as a saved revision.
- **Discard** clears the preview so you can revise the lines.
- **Review in editor** opens the same proposal in Studio to inspect individual changes and warnings.

The guide checks the file revision on disk. If another window saved changes, discard your preview and reload the project before applying.

## 2. Refine one object

Click **Beacon** in the 3D view or pick it in the **Object** menu. The word `it` refers to that selected object. Try these lines together:

```text
Give it a gold metal finish.
Set the scale of it to 1.4.
Set the text of it to "The path is lit.".
```

Click **Preview edit**. Toggle **Show saved** and **Show preview** to compare before and after, then click **Apply & save**. The trees and goal stay intact. Drag to orbit, scroll to zoom, and click **Reset view** to re-center the camera.

To swap the object type while keeping the goal link, select **Beacon** and enter `Make it a blue console.`

## 3. Play and share

Click **Play game**. Move with **WASD**, look around with the mouse (or turn with **Left/Right** and tilt with **Page Up/Down**), walk up to **Beacon**, and press **E** to complete **First light**. Press **F5** to save game progress and **F9** to load it. Player saves stay separate from project revisions.

Use **Undo** in Studio to reverse edits made in the current session. To save a repeatable check, open **Project -> Tools -> Game checks** and test `Complete First light within 30 seconds.` against your saved scene.

## Shortcuts at the bottom of the guide

Apply or discard any open preview before opening another tool from **Project -> Help -> Welcome guide**.

| Button | Purpose |
| --- | --- |
| **AI setup** | Connect ChatGPT, Claude, Gemini, Venice, Ollama, or the GGUF bridge, or switch to offline commands. |
| **Backups** | Inspect earlier snapshots and recover interrupted writes. |
| **Export game** | Build a standalone desktop folder for your saved game. |
| **Docs** | Open the handbook (`README.md`) in your default Markdown or text app. |
| **Support** | Open the bug report form. |

Press **Ctrl+Enter** or **Cmd+Enter** to preview. Press **Esc** to discard an open preview, or to close the guide when no preview is open.

See [Offline commands](PHRASES.md) and [Game checks in Studio](CHECKS_STUDIO.md). To run the automated welcome walkthrough in a temporary workspace, execute `godot --headless --script tests/welcome_test.gd` from the project root. Omit `--headless` and append `-- --capture /absolute/output/directory` in a desktop session to capture screenshots.
