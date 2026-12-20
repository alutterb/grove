# Grove

## Open the project

1. Install [Godot 4.8](https://godotengine.org/download/archive/4.8-stable/).
2. [Download the source ZIP](https://github.com/alutterb/grove/archive/refs/heads/main.zip) and extract it, or run `git clone https://github.com/alutterb/grove.git`.
3. In Godot’s Project Manager, click **Import**, select `project.godot` in the extracted folder and open the project.
4. Select **Grove** in the top toolbar.

## Make a scene

1. Choose **Open empty sky** in the guide.
2. Click **+ Object** and select the box.
3. In **English**, enter `Make it a red lantern named Beacon.`
4. Click **Preview**, then **Apply** to save or **Discard** to cancel.
5. Select **Beacon** and enter `Give it a gold metal finish.` Click **Preview → Apply**.

## Play

1. In **English**, enter `Add a goal named First light: use Beacon.`
2. Click **Preview → Apply → Play**.
3. Move with **WASD**, look with the mouse and press **E** near the lantern to complete the goal.
4. Stop the game with **F8** in Godot.

## Turn a cube into a room

1. Click **+ Object**. Hold **Shift** and left-drag the cube into place.
2. Drag **Width**, **Depth**, **Height**, **Turn** or **Lift** to adjust it. Hold **Ctrl** to snap. Press **Esc** to cancel a drag.
3. With the cube selected, enter `Turn this cube into an art classroom with a table and four chairs.` in **English**. Click **Preview → Apply**.
4. Click a chair in the viewport or expand the room under **World → Objects**. Enter `Color it red.` and click **Preview → Apply**.
5. Select the room to move all its contents. Shift-drag an individual item to move just that item. Use **Undo** to reverse the last change.

[Camera controls, object IDs and room prompts](docs/ROOMS.md)

## Connect a model (optional)

Open **Guide → AI setup**.

- **ChatGPT** — Choose **Continue with ChatGPT**, authorize in your browser, select a model and click **Use ChatGPT plan**.
- **Local model** — Start [Ollama or the GGUF bridge](docs/MODELS.md), select it in Grove, click **Test connection**, choose a model and click **Use model**.

## Export a desktop game

1. Copy the [Godot 4.8 release template for your platform](docs/STANDALONE.md#for-developers) into a `Templates` folder beside the project folder.
2. In Grove, choose **Project → Build standalone game…** and select an output folder outside the project.
3. Run `Game.exe` on Windows, `Game.app` on macOS or `./Game` on Linux. Share the entire output folder, including the license files.

[English commands](docs/PHRASES.md) · [Example games](docs/FIRST_GAMES.md) · [AI setup](docs/CP10-AI.md) · [Restore a backup](docs/RECOVERY.md)
