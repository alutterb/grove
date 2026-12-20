# Grove

##  Setup
1. Install [Godot 4.8](https://godotengine.org/download/archive/4.8-stable/).
2. [Download the source ZIP](https://github.com/alutterb/grove/archive/refs/heads/main.zip) and extract it, or run `git clone https://github.com/alutterb/grove.git`.
3. In Godot’s Project Manager, click **Import**, select `project.godot` in the extracted folder and open the project.
4. Select **Grove** in the top toolbar.

## Connect your LLM
Open **Project → AI setup**.
- **ChatGPT** — Choose **Continue with ChatGPT**, authorize in your browser, select a model and click **Use ChatGPT plan**.
- **Claude** — Run `ant auth login` or set `ANTHROPIC_API_KEY`, then start [the bridge](docs/CP10-AI.md#use-claude-or-gemini). Select **Claude**, click **Test connection**, choose a model and click **Use model**.
- **Gemini** — Set `GEMINI_API_KEY` to a key from Google AI Studio, then start [the bridge](docs/CP10-AI.md#use-claude-or-gemini). Select **Gemini**, click **Test connection**, choose a model and click **Use model**.
- **Local model** — Start [Ollama or the GGUF bridge](docs/MODELS.md), select it in Grove, click **Test connection**, choose a model and click **Use model**.

## Draft a game from one prompt

Choose **Project → Draft game from prompt...**. Describe what the player does in each place, then click **Preview**. For example, try `Relight a coastal beacon. Ask a keeper at the harbor for directions, repair the dynamo in a furnished workshop, then light the lantern on the cliff.`

Click a scene or goal in the review to inspect it. **Discard** keeps the prompt for another try. **Apply replaces the current game.** After applying, select a furnishing in **World**, ask `Color it purple.` and check that **Preview** changes just that object. [How scenes, goals and travel work](docs/CP10-AI.md#draft-a-game).

## Export a desktop game
1. Copy the [Godot 4.8 release template for your platform](docs/STANDALONE.md#for-developers) into a `Templates` folder beside the project folder.
2. In Grove, choose **Project → Build standalone game…** and select an output folder outside the project.
3. Run `Game.exe` on Windows, `Game.app` on macOS or `./Game` on Linux. Share the entire output folder, including the license files.

[English commands](docs/PHRASES.md) · [Example games](docs/FIRST_GAMES.md) · [AI setup](docs/CP10-AI.md) · [Restore a backup](docs/RECOVERY.md)
