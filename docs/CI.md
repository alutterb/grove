# Check the game after an edit

Open **Project -> Tools -> Game checks**. Enter one expectation per line, click **Run checks**, review the results, and click **Save checks**. With no AI connected, you can also enter `Run game checks.` in the prompt box and click **Preview** to run your saved list.

A new project starts with `Check the world.` in `world/checks.txt`, which confirms Grove can load and validate the saved scene (even a blank scene passes this baseline). Add your own lines to catch broken rooms, missing props, or broken routes.

| Goal | Example check |
| --- | --- |
| Keep a landmark in place | `Expect a lantern named Dawn in Hall.` |
| Enforce a prop limit | `Keep at most 12 props in Gallery.` |
| Test a timed route | `Complete Circuit within 45 seconds.` |
| Test a quest outcome | `Complete low_water.done within 90 seconds.` |

See [Game checks in Studio](CHECKS_STUDIO.md) for a walkthrough and [Game checks reference](GAME_CHECKS.md) for the full syntax and limits. Game checks run offline without calling an AI model. Because checks target records in your saved scene, starting a new scene or importing another world can make old checks fail.

## Run checks from the command line

From the directory containing `project.godot`, pick a fresh output folder for each run:

```sh
python3 tools/ci.py --game-only --output ../first-run
python3 tools/ci.py --output ../full-run
```

Both commands copy `world/game.json`, active pages in `world/game.json.parts` (if partitioned), and `world/checks.txt` into an isolated workspace. Commit those files together. Missing files, oversized inputs, or unsupported check lines fail the run. The CI runner ignores player save slots and AI model weights, and requires a trusted checkout.

`--game-only` tests your saved game checks. Omitting `--game-only` runs the full offline Grove engine test suite after your game checks pass, using Godot 4.8, Python 3, and Node.js (set `GODOT` if `godot` is not on your PATH; full speech synthesis tests also need FFmpeg with Flite). [Live model tests](TESTING.md) run as a separate command.

The free-made game groups print `SKIPPED` with what is missing and exit 0, so `tools/verify.py` reports them as passed, on a machine without their [sandbox tools or graphics device](TESTING.md#core-ui-streaming-and-ai-tests), such as a GitHub-hosted runner.

## Inspect the report

Open `index.html` inside the output folder to see which line passed or failed and why. The report is local HTML with no network requests.

| File | Contents |
| --- | --- |
| `summary.json` | Verdict, replay status, runtime versions, and SHA-256 digests of inputs and reports |
| `game.json` | Game check results, diagnostics, movement and interaction traces (separate from `world/game.json`) |
| `results.xml` | JUnit XML report for CI dashboards |
| `engine.json` | Engine test suite output (when you omit `--game-only`) |
| `replayed.json` | Replay output when reproducing a failure |

If an original check failed, the verdict stays failed even if a second run passes. Because reports include check text and logs, keep them private if they contain unreleased names or story lines.

## Reproduce a failure

Keep the failing Git commit and its report folder. Check out that revision with the same binaries and environment, then point `tools/ci.py` at the original report directory:

```sh
python3 tools/ci.py --replay ../first-run --output ../repeat
```

The runner checks input, world, checks, partition page, driver, and runtime digests before replaying, and does not execute commands read from a report. Game replay reruns each check line and compares full results; engine replay reruns the failed group. Any changed source requires a fresh run without `--replay`.

| Command | Exit 0 | Exit 1 | Exit 2 |
| --- | --- | --- | --- |
| Check game or full project | Checks passed | Check failed (including reproduced failure) | Setup or argument error |
| Replay | Original failure reproduced | Different outcome | Refused or could not run |

## Continuous testing

- [Private Git worker](GIT_CI.md) watches a local bare repository you control and runs checks on each push in clean checkouts (requires leaving the watcher process running; no hosted account required).
- [Pull request tests](TESTING.md#saved-game-checks-and-continuous-integration) run a small set of checks on GitHub Actions.
- The optional [Grove verification workflow](../.github/workflows/verify.yml) keeps artifacts for seven days and calls no external AI service. Automatic pushes to `main` stay off until you set the repository variable `GROVE_ENABLE_CI` to `true`; manual workflow dispatch works on demand. GitHub-hosted runs were not verified against a live remote repository during CP10.

## Recorded verification

- [Local Git worker and replay](measurements/05J-git-ci.json): tested a 1-second failure, reproduced it from a Git bundle after fixing to 60 seconds, and confirmed the fix.
- [Full worker run](measurements/05J-worker.json): ran an empty project and the full offline engine suite from a detached checkout.
- [Engine defect replay](measurements/05J-engine-replay.json): caught a deliberate off-by-one prop budget defect and verified single-group replay.
- [Error-path review](CI_REVIEW.md): verified missing landmarks, missing partition pages, altered reports, and mismatched revisions.
- [Workflow syntax check](measurements/05J-workflow.json): parsed workflow YAML and checked shell steps on a local host (live GitHub checkout and artifact upload remain unverified).

These runs test logic and simulated player traversal, not GPU frame rate or hardware memory limits.
