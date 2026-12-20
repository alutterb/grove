# Make your first game in Grove

Choose **Guide** in the Studio toolbar or **Project → Welcome guide**. In English mode you can also enter `Show the guide.` and select **Preview**.

A fresh installation opens the guide once for the untouched starter project. The scene marked **Example** runs in a separate viewport. Choose **Show empty sky** to compare it with your project. **Open empty sky** takes you straight to Studio and leaves your world empty. You can start there with **+ Object**, click the box and enter `Make it a teal lantern named Beacon.`

If you already have a project, the guide opens on your saved work. You can play or edit it without loading an example. For the tutorial from scratch, use a separate fresh copy of Grove.

## 1. Create a scene and goal

The guide uses Grove's offline English mode. It needs no model, account or download. Start with these editable instructions.

```text
Name the game Firefly Grove.
Set the style of Main to oasis.
Set the mood to cozy.
Add a pink tree named Blossom at (-3, -2).
Add a teal tree named Fern at (3, -3).
Add a teal lantern named Beacon at (0, 0).
Add a goal named First light: use Beacon.
```

Try **Noir** or **Dreamlike**. These shortcuts edit the mood line and change the lighting in the example. Use **Restore text** to bring back the starter instructions. Select **Preview scene** to see the result of your complete request.

- **Apply & save** writes the preview as a new project revision.
- **Discard** removes the preview so you can edit your instructions.
- **Review in editor** opens the same proposal in Studio to inspect individual changes and warnings before deciding.

The guide uses the same version check as Studio. If another window saved newer work, discard your preview and reload the project before trying again.

## 2. Refine one object

Click Beacon in the view or choose it from **Object**. Grove interprets “it” using this selection. Try the suggested instructions together.

```text
Give it a gold metal finish.
Set the scale of it to 1.4.
Set the text of it to "The path is lit.".
```

Choose **Preview edit**. Compare **Show saved** with **Show preview**, then **Apply & save**. The surrounding trees and goal stay in place. Try dragging to orbit or scrolling to zoom. **Reset view** changes the camera only.

To try a different kind of game, edit the scene or goal as you would any project. For example, change the lantern to a console by selecting it and entering `Make it a blue console.` The goal still references that object.

## 3. Play and share

Choose **Play game**. Move with **WASD**, look around with the mouse, approach Beacon and press **E**. The interaction completes **First light**. Press **F5** to save game progress and **F9** to load it. Project revisions and player progress are separate.

Use **Undo** in Studio to revisit an earlier edit in the current session. For a repeatable playtest, open **Project → Game checks** and run `Complete First light within 30 seconds.` against the saved world.

## Tools and help

Apply or discard an open proposal before switching tools. Reopen **Guide** at any time to use these shortcuts.

| Control | Use it for |
| --- | --- |
| **AI setup** | Configure an optional model for less structured prompts. |
| **Backups** | Review recovery options and earlier project snapshots. |
| **Export game** | Package the saved game for another player. |
| **Docs** | Open the local guide in your browser. |
| **Support** | Open the support tools. |

**Ctrl+Enter** or **Cmd+Enter** previews instructions. **Esc** discards an open preview in the guide, or closes the guide when there is no preview.

See [English phrases](PHRASES.md) and [saved game checks](CHECKS_STUDIO.md). To rerun the walkthrough in a disposable project, use `godot --headless --script tests/welcome_test.gd` from the project directory. The test exercises the playable goal in the game runtime. It intercepts window launches and tool shortcuts at the Studio boundary. For screenshots, start a graphical session and append `-- --capture /absolute/output/directory` to the same command without `--headless`, using a pre-existing directory.
