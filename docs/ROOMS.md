# Place and edit objects

In a partitioned project opened in the focused editor, choose **Project -> Full editor** before editing rooms or multiple objects.

## Place a box

1. Click **+ Object** in the **SCENE** panel (toggle that panel with **World** in the top toolbar). Grove places a box (`Object 1`) in an open spot near the camera pivot, saves it to `world/game.json`, and selects it.
2. Move the pointer over the box, hold **Shift**, and left-drag it into place.
3. Release to save. If a move or resize overlaps another room, Grove warns you in the status bar after the drag saves (previews warn before you apply). Click **Undo** to restore the previous placement.

| Action | Control |
| --- | --- |
| Select an object | Click the model in the viewport, or click its name in **SCENE** (clicking in **SCENE** frames it) |
| Move on the ground | Shift + left-drag the object |
| Raise or lower | Drag **Lift** up or down (sits beside the selection) |
| Rotate | Drag **Turn** left or right |
| Resize a box or room | Drag **Width**, **Depth**, or **Height** (**Height** sits beside the selection) |
| Resize a furnishing | Drag **Scale** |
| Snap during a drag | Hold **Ctrl** |
| Cancel a drag | Press **Esc** or right-click |
| Delete an object, character or enemy | Select it, then click **Delete object** in **Details** |
| Orbit | Left-drag without Shift |
| Pan | Middle-drag, or Shift-drag empty space |
| Move the camera | Click the viewport, then hold **W**, **A**, **S**, **D** or the arrow keys |
| Zoom | Scroll |
| Center the selection | Click **Frame** |
| Reset the camera | Click **Reset view** |

**Delete object** saves one revision, so **Undo** restores the object. Deleting a room keeps its contents. While a preview is open or a request is running, or while other records still refer to the object, Grove leaves the world unchanged and explains why in the status bar.

## Build a room offline

Confirm the prompt bar reads `No AI · offline commands` (if a model is active, open **AI setup** and click **No AI (offline)**). Select a plain box, enter a prompt, and click **Preview**. **Details** shows a plain-English summary of the room, size, and items (click **Show JSON** to inspect raw fields). Click **Apply** to save the room and its contents as one revision, or **Discard** to return to your box.

Try each prompt on a separate box:

- `Turn this cube into an orbital research lab named Horizon with two machines and a desk.`
- `Transform it into an art classroom with a table named Drafting Station and four chairs.`
- `Turn it into a furnished library.`
- `Turn it into a 12 by 10 lodge room named Inn.`

To set the size first, enter these two lines in one request:

```text
Resize it to 12 by 10.
Set the height of it to 4.
```

An unresized box expands to a 12 x 10 m room with a 4 m ceiling. A resized box keeps its dimensions, with minimums of 4 x 4 m and a 2.6 m ceiling. The room keeps the box ID, position, and rotation.

List up to 64 items per request. Offline commands build built-in furniture types (`table`, `chair`, `desk`, `bench`, `stool`, `sofa`, `bed`, `cabinet`, `bookshelf`, `workbench`, `counter`, `machine`, `fireplace`, `planter`, `rug`) and standard scenery (`console`, `crate`, `barrel`, `lantern`). Unfamiliar item names become plain box placeholders that you can reshape, edit, or replace with a GLB via **Project -> Import GLB on selection...**. Offline room types map to four built-in styles (`studio`, `lodge`, `gallery`, `workshop`).

## Edit one item

1. Expand the room under **SCENE -> Objects**. Click an item in the viewport or tree (clicking in **SCENE** frames it; click **Frame** or double-click to re-center). Its ID appears under its name in **Details**.
2. Enter `Color it red.`, `Move it 1 meter left.`, or `Turn it into a desk.` Click **Preview**, then **Apply**.
3. Search by ID in **Filter objects** under **SCENE**, or reference exact IDs in commands such as `Rotate object_1_chair_2 by 90 degrees.`

## Edit the room as a group

- Select the room in **SCENE**. Moving, lifting, or turning the room carries all attached items with it. Resizing the footprint changes spacing; check clearances after shrinking a room.
- Enter `Add a back door to it.` to add a second entrance.
- Enter `Set the floor finish of it to wood.`, `Set the wall finish of it to brick.`, or `Set the height of it to 5.`
- Select an item and enter `Detach it from its room.` so moving the room leaves that item in place.
- Select the room and enter `Remove it.` to delete the shell while keeping its contents. Review the change list before applying.

## Build and revise rooms with a connected model

For custom geometry and room layouts beyond the offline furniture set, connect a model in **AI setup**.

1. Click **AI setup** in the prompt bar and connect [ChatGPT, Claude, or Gemini](CP10-AI.md) or a [local model](MODELS.md).
2. Click **+ Object** to add a box, or select an existing room or item.
3. Start the prompt with `@structures`, describe the room, dimensions, items, and layout in plain prose, then click **Preview**. Without `@structures`, the general model places ordinary props itself instead of a room layout.
4. The Structures specialist designs the room. As the model works, the prompt bar shows elapsed time, a **Cancel** button, and a live summary grouped into **Thinking** (if the model streams reasoning), **Steps**, and **Edits**. Once the reply finishes, **Details** shows a plain-English summary of the room and its items (click **Show JSON** to inspect raw fields).
5. If a model-built room includes furnishings that cannot fit, Grove keeps the room and every piece it can place. **Details** names each skipped item and states whether it lacked floor space or exceeded the room height. Offline explicit room commands still reject the whole request if a listed item cannot fit.
6. To adjust the room before saving, click **Revise** beside **Discard** and **Apply**, enter a note such as `Make the chairs darker.`, and press **Enter** (or click **Revise** again). You can click an item inside the preview to inspect it before clicking **Revise**; Grove still revises the full room proposal. If you click **Cancel** or the model returns an invalid room, Grove keeps the last valid preview and your note. Click **Apply** to save the final room as one **Undo** step, **Revise** to make another change, or **Discard** to restore the original object and camera.
7. After saving, select one item in the room to edit or revise it on its own, or open **AI setup** and click **No AI (offline)** to switch back to offline commands.

## Move objects in Godot's 3D view

In the full Godot editor, click **Open in Godot** in Grove's top toolbar. Godot opens `res://world/grove_view.tscn` on its 3D screen, with one node for each object, character and enemy in the zone Grove shows. Click a model in the viewport or a node in the Scene dock, then move, turn or scale it with Godot's own tools or the Inspector.

Grove saves your Godot moves to `world/game.json` as one **Undo** step when you:

- switch back to the Grove screen;
- press **Ctrl+S**;
- run the game with **F5** or Grove's **Play** button;
- switch to another scene tab;
- click **Sync Godot** in Grove's toolbar.

Use Godot's **Ctrl+Z** before one of these steps and Grove's **Undo** after it. A visit to the Script or 2D screen keeps Godot's undo history. Switching to the 3D screen shows the edits you made in Grove since the last sync. If you float the 3D screen beside Grove, click **Sync Godot**, press **Ctrl+S** or run the game to save your moves.

Grove stores position, height, a turn around the up axis and one even size. It puts the object back and explains why in the status bar when you:

- tilt, stretch or mirror an object;
- turn or resize a character or enemy, or lift an enemy;
- move an object that Grove also moved since the last sync (Grove keeps its own placement).

Delete an object's node in Godot and Grove deletes the object in the same **Undo** step as your moves. Grove keeps the object, puts its node back and names the reason when a goal, quest, dialogue line or other record still needs it, or when Grove also changed it since the last sync. Grove also keeps the object when you cut and paste its node or change the node's type. Deleting a room shell keeps the objects inside the room.

Duplicate a node in Godot and Grove adds a copy of the object with a new ID and a numbered name, such as `crate_2` and "Crate 2", where the copy sits. The copy takes the object as Grove has it now, so a color or name you changed in Grove since the last sync carries over. Grove then replaces the copied node with its own node for the new object, and nodes you placed under the copy stay in the view. A copy of a room shell copies the shell only. When a room has exactly one copy in a sync, every copy of its objects made in that sync joins that room copy, even if you copied them separately. Objects copied in a sync without their room join the original room. If you copy a room more than once in one sync, or Grove declines its only copy, Grove declines the copies of its objects too. Grove declines a copy, with a note, when it breaks one of Grove's rules (for example it goes over the zone's triangle budget or you tilted it), when Grove removed the object or moved it to another zone since the last sync, or when the original node is gone, as after a cut and paste. A node whose type you changed is declined the same way. A declined copy stays in the view scene only as a plain node, and Grove never adds it later.

Scripts and nodes you add in Godot, such as a light or an empty node, stay in the view scene and never ship with the game. While Grove is busy or shows a preview, or after another editor changes the world file, Grove keeps your moves, deletes and copies in the view, and **F5** refuses to start the game until Grove can save them.

Run the game with **F5**, not **F6**: the view scene holds only placement nodes. Grove rebuilds the view from the world, so git ignores the file. **Open in Godot** stays off in the focused editor.
