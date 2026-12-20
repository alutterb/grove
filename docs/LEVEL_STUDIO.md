# Floor inspector

Open **Floors** above the viewport in the full Studio editor. The same view opens from **Project → Floor inspector** or the **Inspect floors** link on a proposed change. The inspector uses the current project or the open proposal. Its camera, visibility settings and floor selection are local to the editor.

## Try it in Tides

1. In **English** or **Brief**, send `Open the Tides example.` as a single request. You can also choose **Project → Floor study · Tides**.
2. Open **Floors** before applying the proposal. Pick **Crossing** in the list. In the X elevation view the bridge spans **Passage** at the same horizontal position, four meters above its floor.
3. Choose **Steps**, then **Frame**. Its entry and exit read **Ground → Sunrise**. The arrow on **Plan** points uphill.
4. Choose **Review changes**. Applying the study replaces the current world. Choose **Discard** to leave your world as it was, or **Apply** in a scratch project to try editing it.
5. In the accepted Tides project, send `Show floor plan at 4 meters.` and select **Observatory**. Click **0 m** on the elevation diagram to isolate the room below it. Select **Archive**, choose **Orbit**, then **Frame**.
6. In the inspector's English field, enter `Set the style of it to lodge.` and choose **Preview**. Compare the new walls with the original room. **Review changes** returns to Studio for **Apply** or **Discard**.

For a second study, send `Open the Kiln example.` and inspect **Ramp**. Switch to the **Z axis** to see its incline. Use the scene picker to visit **Foundry** and compare **Slide** with **Ramp**.

## Design a place

In a blank project, try this as one request in Studio's English editor.

```text
Build a five-story lodge building named Beacon at (0, 0).
```

Each room, landing, stair and link is separately selectable. Inspect any height with **Floors**. Once accepted, you can use commands like `Show floor plan at 8 m.` and `Inspect floors.` in English or Brief. Select a room and try one of these edits in the inspector.

```text
Set the style of it to workshop.
Add a right door to it.
Disable windows on it.
```

Send one instruction at a time from the inspector. For a batch, choose **Select in scene** and use Studio's multiline editor. That also carries the selection to the local or external model. Changes to elevation, position or dimensions can separate previously connected pieces. Review their neighbors and walk the resulting route before relying on it.

## Reading the view

- **Orbit** uses drag to rotate, Shift and drag to pan, and the wheel to zoom. **Cutaway** hides walls facing the camera. Editor previews omit roofs. Game lighting and collision stay unchanged.
- **Plan** looks straight down with north at the top. Drag to pan. Colored outlines show footprints. Gold highlights stairs and ramps, blue marks rooms and tunnels, mint marks bridges and decks, and violet marks other props.
- **Elevation** shows a side projection along X or Z. Click a height to isolate it or a projected shape to select it. The horizontal and vertical scales fit independently. Overlapping outlines can represent objects at different depths.
- **Floor** filters by absolute placement height. A connecting stair or ramp remains visible along its rise. Use **All floors** to restore the rest of the scene. The list includes structures, props with explicit heights and a selected ordinary prop. Filter by name or shape.
- **Fit** frames the floor pieces in view. **Frame** centers the selection. In a streamed world the 3D view and elevation diagram cover the loaded window. Pick a distant entry in the scene list to move the window.
- The surface readout samples the selected object's center, or points just beyond each end of a slope. It gives a quick check for missing support. It does not test headroom, doorway clearance or whether a player can complete the route.

The inspector accepts edits only when there is no open proposal. Invalid edits leave the world unchanged. Closing the inspector with **Esc** preserves any open proposal.

## Verification

From the project directory run `godot --headless --script tests/levels_studio_test.gd`. The test creates a disposable project, opens both studies, checks elevation, isolation, cutaways, editing, selection and discard, then removes the project and its partition pages.
