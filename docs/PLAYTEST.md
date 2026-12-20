# Ten-minute newcomer playtest guide

No human participants have run this study yet. The automated pilot below exercises Grove's editor and runtime, not human learning time.

[Open moderator sheet](PLAYTEST.html) · [Print notes sheet](PLAYTEST_NOTES.txt) · [Three starter games](FIRST_GAMES.md) · [Pilot data](measurements/10-first-games.json)

## Before the session

Prepare a clean copy of Grove, Godot 4.8, and a writable directory. Test startup, input devices, and any requested accommodations ahead of time. Offer keyboard camera controls (**Left/Right**, **Page Up/Down**) alongside mouse look. Use fictional scenes with no personal accounts, private projects, or real credentials.

Explain what you will observe and ask consent to take notes. Participants may stop at any point. Skip screen recording by default. Agree who sees the notes, when you will delete them, and how to withdraw; honor requests to stop and discard data.

Invite newcomers across a range of game-making experience and rotate the three tasks. Record a participant's second game as practice, separate from first attempts.

## Choose one task and one method

| Task | Mark playable outcome when |
| --- | --- |
| Build a crafting game that combines two ingredients and delivers the result to an object. | The player crafts the item and activates the target object. |
| Build a story where a character offers two endings and remembers the player's choice. | The player finishes one ending and sees the follow-up reflect that choice. |
| Build a timed uphill course with a turn, a finish, and a restart. | The player reaches the finish before the deadline. |

- **Guided**: supply the matching [offline instructions and checks](FIRST_GAMES.md) to test following and modifying an example.
- **Independent offline**: give only the task and Grove's built-in help, keeping samples hidden; log any command the participant could not express.
- **AI model**: give only the task using a preconfigured model in **AI setup**; record the provider, model name, manual edits, and any switch back to offline commands.

Report each method on its own. Count switching methods as a hint and record the timestamp. Log model proposal errors, rejected offline commands, and runtime bugs as distinct categories.

## What to observe

1. Start the timer once the participant sees the empty scene and task. Let the participant type. Record first preview and first save timestamps.
2. Have the participant click **Play**. Mark a playable outcome once the game responds as listed above. Record each hint and include retries and model waits in elapsed time.
3. At 10 minutes, mark any unfinished attempt. Let the participant continue if they choose, logging completion at its actual time. Sessions stopped before reaching a playable outcome stay marked incomplete.
4. Ask the participant to change one object without affecting nearby items, predict the diff before applying, and close and reopen Grove to confirm persistence.
5. Ask the participant to save a passing check in **Project -> Tools -> Game checks**, build a playable pack via **Project -> Build playable pack...**, and launch it to confirm the change carried over. For a deeper check, test the second ending, skip a crafting ingredient, or miss and retry the timer.
6. Ask two closing questions: "Where did the result first differ from what you expected?" and "What would you change next?" Review your notes with the participant.

[PLAYTEST.html](PLAYTEST.html) runs offline in a browser with no upload or persistent storage (reloading clears the form); click **Finish** before downloading JSON notes, and inspect notes before sharing. To file an issue, open **Project -> Help -> Bug report** (or enter `Report a bug.` offline), check the report text for private details, and click **Copy report**.

## Report a round

Group counts by task and method. Include all consented first attempts in the denominator, list unfinished runs, and split 10-minute completions with and without hints. Keep successful export counts in their own column, with exact times or medians plus sample size. List crashes, lost edits, and inaccessible controls even if the participant worked around them.

## Automated pilot (19 December 2026)

[tests/first_games_test.gd](../tests/first_games_test.gd) ran each game in its own empty workspace: submitted the offline commands, verified preview left disk untouched, applied, reopened Studio, previewed and discarded a single-prop recolor, saved game checks, and exported both JSON and a `.pck` file. Saved bytes matched the reviewed world in all three runs with no AI model involved.

| Game | Proposed changes | Saved checks | Keyboard run on exported `.pck` |
| --- | ---: | ---: | --- |
| Tin Orchard | 27 | 4 of 4 | Collected both ingredients, crafted Pear, activated Heart |
| Paper Moon | 21 | 5 of 5 | Reached home and sky endings in separate runs and verified follow-ups |
| Bell Sprint | 24 | 4 of 4 | Missed deadline, used Retry, and finished in 11.05 s |

Scripted runs injected keyboard input into a 60 Hz Godot player (the separate four-stop walking check in Bell Sprint took 11.93 s).

### Software render and memory sample

One Linux process per pack ran Godot 4.8 at 960 x 600 using compatibility GL on Mesa llvmpipe (CPU software rendering) with dummy audio, measuring 120 frames after 20 warm-up frames:

| Game | Mean FPS | Median frame | 95th percentile | Peak process RSS |
| --- | ---: | ---: | ---: | ---: |
| Tin Orchard | 3.80 | 230.1 ms | 469.5 ms | 502.4 MiB |
| Paper Moon | 3.42 | 255.8 ms | 492.9 ms | 393.4 MiB |
| Bell Sprint | 3.00 | 310.4 ms | 542.2 ms | 386.3 MiB |

These frame rates are too slow for real-time play and reflect software rendering on that test host, not hardware GPUs. Peak RSS is Linux `VmHWM` including the engine and renderer. Raw counters, frame intervals, and hashes live in [10-first-games.json](measurements/10-first-games.json). Hardware GPUs, long sessions, accessibility, and human trials remain unmeasured.

## Reproduce the pilot

Run from the directory containing `project.godot` (omit `--render` for headless runs, and pass `--godot /path/to/godot` if needed):

```sh
godot --headless --fixed-fps 60 --script tests/first_games_test.gd
python3 tools/first_games.py ../first-games-run --render
```

[tools/first_games.py](../tools/first_games.py) writes `pilot.json` and one folder per game using [first_games_pilot.gd](measurements/first_games_pilot.gd).
