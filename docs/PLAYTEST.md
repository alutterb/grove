# Can a new author make a playable game in ten minutes?

This study is ready to run. **No people have participated yet.** The automated pilot below exercises the engine and the editor. Its timings do not measure how long someone takes to learn Grove.

[Open the moderator sheet](PLAYTEST.html) · [Print a notes sheet](PLAYTEST_NOTES.txt) · [Get the three games](FIRST_GAMES.md) · [Inspect the pilot data](measurements/10-first-games.json)

## Before the session

Give the participant a clean copy of Grove, Godot 4.8 and a writable folder. Test launch, input and any requested accommodations before starting. Offer keyboard controls as well as mouse look. Use fictional content. Avoid accounts, private projects and personal prompts.

Explain what you would like to observe and ask permission to take notes. The participant can stop at any time. Skip recording by default. Agree who will see the notes, when they will be deleted and how to withdraw. Respect requests to stop and discard a session.

For an initial round, invite newcomers with different levels of experience using game tools. Rotate challenges across participants. A second project by the same person measures practice. Keep it separate from first attempts.

## Choose one task and one method

| Task to give the participant | Mark the first playable outcome when |
| --- | --- |
| Build a crafting game. Combine two ingredients and offer the result to an object. | The player crafts and delivers the result. |
| Build a story. A character offers two endings and remembers the choice. | The player reaches one ending and the follow-up reflects their decision. |
| Build a timed uphill course with a turn, a finish and a way to retry. | The player reaches the finish before the deadline. |

- **Guided** — Give the participant the matching [English instructions and checks](FIRST_GAMES.md). This measures whether they can use and change an example.
- **Independent English** — Give only the task and Grove's normal authoring help. Keep the sample out of sight. Record any command they could not express.
- **Model** — Give only the task. Use an already configured model. Record its name and version and let the participant write the request. Document corrections and any fallback to the offline grammar.

Keep results for each method separate. Count a switch of methods as assistance and record when it happened. Explicitly distinguish an error in the model's proposal, a rejected command and a failure during play.

## What to observe

1. Start the timer when the participant sees the empty sky and task. Ask them to try it in their own way. Let them do the typing. Record first preview and first application separately.
2. Have them play. Mark a playable outcome only after observing the game respond as described above. Record each hint when given. Include retries and model waits in elapsed time.
3. At ten minutes, mark any unfinished task. Continue if the participant wants to. Record a later success at its actual time. A session stopped early with no outcome stays incomplete.
4. Ask them to change one object without affecting nearby objects. Have them predict the effect before applying. Ask them to close and reopen the design and check what persisted.
5. Ask them to save a relevant passing check, then build and run a playable pack. Verify the game opens with the reviewed change. For a deeper test, try the other ending, omit a required ingredient or deliberately miss and restart the race.
6. Ask “Where did the result first differ from what you expected?” and “What would you change next?” Review your notes with the participant.

The [timing sheet](PLAYTEST.html) runs offline. Use **Finish** before downloading a JSON observation. Review the notes first. It has no upload function and keeps no browser storage. Reloading clears the current attempt. For a bug, use **Project → Feedback and bug reports → Copy report**, or enter `Report a bug.` in English. Check for private content before sharing anything.

## How to report a round

Report observed counts by task and method. Include all consented first attempts in the denominator and list unfinished attempts separately. Count successes by ten minutes both with and without hints. Report the number that launched an export separately. Include exact elapsed times or a median for completed attempts with its sample size. List crashes, lost changes and inaccessible controls even if the participant subsequently succeeded. Investigate those failures before expanding a trial.

## Automated pilot · 19 December 2026

The [Studio exercise](../tests/first_games_test.gd) used three private empty projects. For each game it submitted the English, reviewed the proposed changes, checked that preview left the file untouched, applied, closed Studio and reopened the saved design. It then previewed and discarded a one-object color edit, ran and saved game checks, reopened the checks and exported both editable JSON and a playable PCK. The saved bytes matched the reviewed design in each case. No local model was involved.

| Game | Proposed changes | Saved checks | Separate keyboard run on the exported pack |
| --- | ---: | ---: | --- |
| Tin Orchard | 27 | 4 of 4 | Collected both ingredients, made a Pear and activated Heart |
| Paper Moon | 21 | 5 of 5 | Reached home and sky in separate runs, then verified each follow-up |
| Bell Sprint | 24 | 4 of 4 | Deliberately missed, restarted and won in 11.05 seconds after retry |

The full runs injected keys into a 60 Hz Godot player. The four-stop walking check in Bell Sprint took 11.93 seconds. It is a separate route exercise. The keyboard run tested the actual controls and outcome. The editor timings in the JSON include orchestration and a separate process for movement checks.

### Render and memory sample

One additional Linux process per pack ran Godot 4.8 stable at 960 × 600 with the compatibility renderer and Mesa llvmpipe, a CPU software renderer. The observer waited for 20 draws, then measured wall time across 120 rendered frames with short keyboard turns at the starting location. These runs used the desktop renderer and variable time. They exclude startup and use dummy audio.

| Game | Mean FPS | Median frame | 95th percentile | Peak process RSS |
| --- | ---: | ---: | ---: | ---: |
| Tin Orchard | 3.80 | 230.1 ms | 469.5 ms | 502.4 MiB |
| Paper Moon | 3.42 | 255.8 ms | 492.9 ms | 393.4 MiB |
| Bell Sprint | 3.00 | 310.4 ms | 542.2 ms | 386.3 MiB |

**These frame rates were too slow for comfortable real-time play.** They describe this shared software-rendered host. Repeat on target hardware before drawing conclusions about desktop performance. Peak RSS is Linux `VmHWM` at the end of the sample and includes the engine and renderer. The [raw data](measurements/10-first-games.json) also records Godot's own memory counters, frame intervals, game pack fingerprints and observed events. Long sessions, hardware GPUs, accessibility and actual human completion remain unmeasured.

## Reproduce locally

Use Godot 4.8 from the directory containing `project.godot`. The first command runs the editor workflow in disposable projects. The second uses Python 3 to retain all exports, exercise four outcomes in separate players and measure each game on an available desktop display. Supply a fresh output directory. Omit `--render` for headless testing.

```sh
godot --headless --fixed-fps 60 --script tests/first_games_test.gd
python3 tools/first_games.py ../first-games-run --render
```

Use `--godot` with the executable path if needed. The [local runner](../tools/first_games.py) writes `pilot.json` plus one folder per game. The [pack observer](measurements/first_games_pilot.gd) records only its scripted play session. The moderator sheet is independent of the runner.
