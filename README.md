# Grove

Grove is a Godot 4.8 plugin for building 3D games with AI staff. You direct the design, select one object, room, or rule at a time, and have connected models make targeted edits inside Godot. Grove shows each proposal as a 3D preview and diff before saving. Built-in offline commands work with no account or model.

## Setup

1. Install [Godot 4.8](https://godotengine.org/download/archive/4.8-stable/), or download a packaged desktop bundle using [the install guide](docs/INSTALL.md).
2. [Download the source ZIP](https://github.com/alutterb/grove/archive/refs/heads/main.zip) and extract it, or run `git clone https://github.com/alutterb/grove.git`.
3. Open Godot's Project Manager, click **Import**, select `project.godot` in that folder, and open the project.
4. Click **Grove** in Godot's top toolbar.

On a fresh empty scene, Grove opens the [Welcome guide](docs/WELCOME.md) with a three-step starter project (Firefly Grove). Click **Preview scene**, then **Apply & save** to follow that tutorial, or click **Open empty scene** to go to the editor.

## Build a first scene and playable goal

With no AI connected, the prompt bar reads `No AI · offline commands` and runs built-in commands.

1. Click **+ Object** in the **SCENE** panel to place and select a box (`Object 1`).
2. Enter `Make it a red lantern named Beacon.` and click **Preview** (or press **Ctrl+Enter** / **Cmd+Enter**).
3. Review the 3D preview and change list, then click **Apply** to save or **Discard** to cancel.
4. With **Beacon** selected, enter `Give it a gold metal finish.` Click **Preview**, then **Apply**.
5. Enter `Add a goal named First light: use Beacon.` Click **Preview**, then **Apply**.
6. Click **Play** in the top toolbar. Move with **WASD** (hold **Shift** to sprint), look with the mouse (or **Left/Right** and **Page Up/Down**), approach **Beacon**, and press **E** to complete the goal.
7. Press **F8** in Godot to stop the game.

## Turn a box into a room

Continue in the same scene, or start clean with **Project -> New empty scene**, then **Apply**.

1. Click **+ Object**. Hold **Shift** and left-drag the box into place.
2. Drag **Width**, **Depth**, **Height**, **Turn**, or **Lift** in the viewport to shape the box. Hold **Ctrl** to snap. Press **Esc** or right-click to cancel a drag.
3. With the box selected, enter `Turn this cube into an art classroom with a table and four chairs.` Click **Preview**, then **Apply**.
4. Select one chair in the viewport, or expand the room under **SCENE -> Objects** (clicking an item in **SCENE** selects and frames it; click **Frame** to re-center). Enter `Color it red.` Click **Preview**, then **Apply**.
5. Select the room to move or turn the room and its attached items as a group. Shift-drag one item to move it on its own. Click **Undo** to reverse the last saved change.

See [Place and edit objects](docs/ROOMS.md) for camera controls, object IDs, and room commands.

## Connect an AI model

Click **AI setup** in the prompt bar (or open **Project -> AI setup**).

- **ChatGPT**: click **Continue with ChatGPT**, finish sign-in in your browser, pick a model (and an **Effort** level if shown), and click **Use ChatGPT plan**. See [AI setup (ChatGPT, Claude, Gemini, Venice)](docs/CP10-AI.md).
- **Claude**: run `ant auth login` or set `ANTHROPIC_API_KEY`, then start [the bridge](docs/CP10-AI.md#use-claude-gemini-or-venice). Open the **Claude** tab, click **Test connection**, pick a model (and an **Effort** level if shown), and click **Use model**.
- **Gemini**: set `GEMINI_API_KEY` to a key from Google AI Studio, then start [the bridge](docs/CP10-AI.md#use-claude-gemini-or-venice). Open the **Gemini** tab, click **Test connection**, pick a model (and an **Effort** level if shown), and click **Use model**.
- **Venice**: set `VENICE_API_KEY` to a key from venice.ai, then start [the bridge](docs/CP10-AI.md#use-claude-gemini-or-venice). Open the **Venice** tab, click **Test connection**, pick a model (and an **Effort** level if shown), and click **Use model**.
- **Local model**: start Ollama or the GGUF bridge, open the **Ollama** or **GGUF bridge** tab, click **Test connection**, pick a model (and an **Effort** level if shown for Ollama), and click **Use model** (or **Use grove.agents.json defaults** for per-role assignments). See [Local models](docs/MODELS.md).

Models with documented effort levels show an **Effort** menu beside the model list at the provider's default, and that level lasts for the editor session. Models without effort control (including GGUF bridge and some ChatGPT models) hide the menu. After you connect a provider, prompts in the chat box go to the general model. It sees your project and every kind of record Grove stores, and it builds or edits records from your prompt. The model decides how many edits to send. It can continue over several replies, each with the changes so far. You can review them together in one preview. To use a specialist instead, start the prompt with its name, as in `@writing Make the sign friendlier.` The names are the roles in `grove.agents.json`, such as `@structures`, `@textures` and `@archivist`. If the model sends an edit Grove cannot use, you can see the problem in the live view. Grove keeps the valid edits and asks the model to correct its reply. After visual edits, Grove also sends [preview pictures](docs/CP10-AI.md#preview-pictures-for-the-model) to models that accept them so they can fix mistakes; you can turn this off in **AI setup**. If the model asks a question, the run stops and Grove shows it to you. Watch the model’s progress and edits in the side pane. The status bar shows elapsed time. Click **Cancel** in the prompt bar to stop. You can submit more edits while one runs; see [Several model jobs at once](docs/CP10-AI.md#several-model-jobs-at-once). Once the reply finishes, Grove shows a plain-English change summary in **Details** (click **Show JSON** to inspect raw fields). Click **Revise** beside **Discard** and **Apply** to send a follow-up change without losing the current preview, or click **Apply** to save. To return to offline commands, open **AI setup** and click **No AI (offline)**.

## Draft a game from one prompt

With a model connected in **AI setup**, choose **Project -> Draft game from prompt...**. Describe the game you want, then click **Preview**. For example, try `Relight a coastal beacon. Ask a keeper at the harbor for directions, repair the dynamo in a furnished workshop, then light the lantern on the cliff.`

Drag the divider beside the scene to resize the live stream. Grove waits through silent stretches on ChatGPT, Claude, Gemini and Venice. Click **Cancel** to stop and preview the completed replies. Your saved game stays unchanged until you click **Apply**. Click a zone or goal in the review to inspect it. You can apply or discard a whole-game draft. **Discard** keeps your prompt for another try. **Cancel** exits draft mode. **Apply replaces the current game** (click **Undo** to restore it). After applying, select a furnishing in **SCENE**, ask `@textures Color it purple.`, and check that **Preview** changes only that object. You can **Revise**, **Apply**, or **Discard** this edit. See [Draft a game](docs/CP10-AI.md#draft-a-game) for how the model builds a game over several replies.

## Let the model build a whole game its own way

On Linux, choose **Project -> Free-made game...** and describe the game in chat. The model writes an ordinary Godot project with its own scenes, scripts, characters and assets, and runs it in a sandbox while it works. **Watch** moves the 3D view to what the model is changing. Grove lists the items it finds so you can select one and ask for changes. Files stay out of the game until you click **Apply**. See [Free-made games](docs/CP10-AI.md#free-made-games) for requirements, internet access, and export.

## Export a desktop game

1. Copy the [Godot 4.8 release template for your platform](docs/STANDALONE.md#for-developers) into a `Templates` folder beside the project folder.
2. Choose **Project -> Build standalone game...** and pick an output folder outside the project.
3. Run `Game.exe` on Windows, `Game.app` on macOS, or `./Game` on Linux. Share the entire output folder, including `LICENSE`, `THIRD_PARTY_NOTICES.txt`, and `ASSET_CREDITS.txt`.

## Guides

- [Place and edit objects](docs/ROOMS.md) for handles, camera controls, object IDs, and room commands.
- [Welcome guide](docs/WELCOME.md) for the built-in Firefly Grove tutorial.
- [Your first game in Grove](docs/FIRST_GAMES.md) for three ten-minute starter games (Tin Orchard, Paper Moon, Bell Sprint).
- [Offline commands](docs/PHRASES.md) for the built-in command syntax.
- [AI setup (ChatGPT, Claude, Gemini, Venice)](docs/CP10-AI.md) for ChatGPT sign-in, Claude, Gemini and Venice bridge setup, live streaming, proposal revisions, game drafting, free-made games, data handling, and error recovery.
- [Local models](docs/MODELS.md) for Ollama, the GGUF bridge, and `grove.agents.json` specialist roles.
- [Share a desktop game](docs/STANDALONE.md) for standalone builds, templates, and `.pck` export.
- [Backups and recovery](docs/RECOVERY.md) for restoring earlier versions and handling interrupted writes.
- [Check the game after an edit](docs/CI.md) for saved game checks and CI runs.
- [Install desktop bundles](docs/INSTALL.md) for packaged archives and project paths.
- [Verification and tests](docs/TESTING.md) for running the test suite.
- [Support](SUPPORT.md) and [Contributing](CONTRIBUTING.md).
