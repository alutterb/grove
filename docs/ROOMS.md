# Place and edit objects

In a partitioned project, choose **Project → Full editor** before changing multiple objects.

## Place a box

1. Click **+ Object**. Move the pointer over the new cube.
2. Hold **Shift** and drag with the left mouse button.
3. Release to save. Click **Undo** to restore the previous placement.

| Action | Control |
| --- | --- |
| Select an object | Click the model or its name in **World** |
| Move it horizontally | Shift + left-drag the object |
| Raise or lower it | Drag **Lift** vertically |
| Rotate it | Drag **Turn** horizontally |
| Resize a box or room | Drag **Width**, **Depth** or **Height** |
| Resize a furnishing | Drag **Scale** |
| Snap during a drag | Hold **Ctrl** |
| Cancel a drag | Press **Esc** or right-click |
| Orbit | Left-drag without Shift |
| Pan | Middle-drag, or Shift-drag empty space |
| Zoom | Scroll |
| Center the selection | Click **Frame** |

## Build a room

Select a plain box and choose **English**. Enter a request, then click **Preview**. Use **Apply** to save the room and its contents together or **Discard** to return to your box.

Try each prompt on a separate box.

- `Turn this cube into an orbital research lab named Horizon with two machines and a desk.`
- `Transform it into an art classroom with a table named Drafting Station and four chairs.`
- `Turn it into a furnished library.`
- `Turn it into a 12 by 10 lodge room named Inn.`

To set the size first, enter these two lines in one request.

```text
Resize it to 12 by 10.
Set the height of it to 4.
```

A fresh cube expands to a 12 × 10 m room with a height of 4 m. A resized box uses its dimensions, with minimum room dimensions of 4 × 4 m and a height of 2.6 m. The room retains the box ID, position and rotation.

List the items you want, up to 64 per request. In offline **English** mode, Grove uses a named placeholder for an unfamiliar item. Select it to change its shape, edit its parts or import a GLB. For custom shapes in the original request, [connect a model](MODELS.md), select **Auto** and describe each object and its placement.

![Expanded classroom with the original cube ID and a separate ID for each chair and table](measurements/11-room.webp)

## Edit one item

1. Expand the room in **World → Objects**. Click an item in the tree or the viewport. Find its ID under its name in **Details**.
2. Enter `Color it red.`, `Move it 1 meter left.` or `Turn it into a desk.` Click **Preview → Apply**.
3. To address it later, search for the ID in **World**. Use the exact ID in commands such as `Rotate object_1_chair_2 by 90 degrees.`

## Edit the group

- Select the room in **World**. Move, lift or turn it to carry all attached items with it. Resizing the footprint changes spacing. Check clearances after shrinking a room.
- Enter `Add a back door to it.` to add a second entrance.
- Enter `Set the floor finish of it to wood.`, `Set the wall finish of it to brick.` or `Set the height of it to 5.`
- Select an item and enter `Detach it from its room.` to keep it in place when you next move the room.
- To remove the shell and keep the contents, select the room, enter `Remove it.` and review the changes before applying.

## Use an external model

1. Click **+ Object**. Select **External** and **Auto**.
2. Enter `Turn this cube into a listening room for studying whale songs on a floating science station. Add a custom underwater microphone display, a desk, two chairs, a pair of planters, and a storage cabinet. Give everything distinctive names. Leave a clear path from the front entrance.`
3. Click **Prepare**. Review the shared context, click **Copy request** and paste it into your model.
4. Paste the JSON response into Grove. Choose **Review reply**. Inspect the room and click **Apply** or **Discard**.
5. Select one of the two chairs. Use the same steps to replace it, or switch to **English** to edit it directly.

![An external model's design in Grove, with seven individually named objects in a rotated room](measurements/11-external.webp)
