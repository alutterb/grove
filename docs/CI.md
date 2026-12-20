# Check the game after an edit

Open **Project → Game checks**. Type what should stay true in your world, one request per line. Test a proposed list, review the results and select **Save checks**. Run the saved list later with `Run game checks.` in the English editor.

A project starts with one check, `Check the world.` It ensures that Grove can load and validate the current saved game. A blank world can pass this check. You decide what counts as a regression for your design.

| What you want to protect | Example instruction |
| --- | --- |
| A landmark in an exhibition | `Expect a lantern named Dawn in Hall.` |
| A limit in a puzzle room | `Keep at most 12 props in Gallery.` |
| A race through a world | `Complete Circuit within 45 seconds.` |
| A particular story outcome | `Complete low_water.done within 90 seconds.` |

Use the [Studio instructions](CHECKS_STUDIO.md) for a complete example and the [language reference](GAME_CHECKS.md) for matching, scope and limits. Grove understands a defined set of English patterns offline. It does not send game checks to an AI model. Check targets are part of your game, so creating a project from scratch or importing another world can make earlier checks fail.

## Run without opening the editor

From the folder containing `project.godot`, run one of these commands. Pick a new output directory each time.

```sh
python3 tools/ci.py --game-only --output ../first-run
python3 tools/ci.py --output ../full-run
```

Both run your saved instructions on an isolated copy of `world/game.json`, the active pages in `world/game.json.parts` if present, and `world/checks.txt`. Commit those inputs together. Missing files, excessive inputs and unsupported requests stop the check. The CI driver does not read player save slots or use model weights. A script run requires a trusted checkout.

The second command runs Grove’s engine suite after the game passes. The engine groups get private example fixtures. They include large worlds, CLI approvals, the local bridge tests, a sustained encounter and pack launches. Use desktop Godot 4.8, Python 3 and Node.js. Set `GODOT` to the executable path if needed. The full speech tests also need FFmpeg with Flite. [Live model tests](TESTING.md) run separately.

## See the result

Open `index.html` in the result folder. It identifies which English instruction failed and why. The report is a local file. It contains no network code.

| File | Evidence |
| --- | --- |
| `summary.json` | Original verdict, reproduction outcome, runtime versions, input and report fingerprints |
| `game.json` in the report folder | Test results, diagnostics, movement and interaction traces. This file contains results only. Keep it separate from your world. |
| `results.xml` | JUnit results for build dashboards |
| `engine.json` | Engine group outputs when those checks ran |
| `replayed.json` | Automatic or requested reproduction of a failure |

The original verdict remains failed even if a second attempt passes. A different trace or diagnostic is worth investigating. Setup errors may prevent testing or leave an incomplete report. Output includes the wording of your checks and test logs, so keep it private when it contains unreleased names or story details.

## Reproduce after another change

Preserve the failing revision in Git and retain the report separately. Restore the same trusted checkout, binaries and environment. From that checkout, point Grove at the original results directory.

```sh
python3 tools/ci.py --replay ../first-run --output ../repeat
```

The driver checks the Grove test inputs, game, suite, referenced page bytes, CI driver and runtime versions. It also checks the result files against their recorded digests. Digests detect inconsistent files. They do not establish the origin of a checkout. The driver never runs a command from a report.

Game reproduction runs every original instruction and compares the full result. Engine reproduction runs the failed group alone and compares its exact command details and output. Timings embedded in engine logs can cause a mismatch. If a prior failure is no longer repeatable, preserve both results. A changed checkout needs a fresh run.

| Command | Exit 0 | Exit 1 | Exit 2 |
| --- | --- | --- | --- |
| Check game or full project | Checks passed | Original check failed, including a reproduced failure | Setup or argument error |
| Replay | Same failure reproduced | Different result | Refused or could not run |

A replay that exits successfully confirms the old failure. Open a fresh result directory for the corrected revision.

## Make it continuous

- [Private Git worker](GIT_CI.md) watches a bare repository you control. An opt-in worker runs new revisions in clean checkouts and retains each result separately. A terminal process must stay running to watch pushes. No subscription is required.
- The included [GitHub Actions workflow](../.github/workflows/verify.yml) is optional. Its contents belong at the repository root. It retains results for seven days, including failures. The job uses no external model service. Automatic owner pushes to `main` require the repository variable `GROVE_ENABLE_CI` set to `true`. Manual dispatch remains available. Check your hosting plan and permissions before enabling runs. No repository was connected or published during this release.

## What was verified

- [Two pushes and an archived replay](measurements/05J-git-ci.json). A private local Git worker tested an impossible one-second trip, reproduced the failure, then tested a 60-second deadline on the same world. A separate checkout restored the failed commit from a Git bundle after the correction and reproduced it again.
- [Full worker run](measurements/05J-worker.json). A separate detached checkout checked a new empty project and ran the complete offline engine suite. A disposable test worker was used. This release does not leave a background service running.
- [Engine defect](measurements/05J-engine-replay.json). A deliberate off-by-one change in a private copy caused a zero-prop world to exceed a zero-prop budget. The runner reproduced the failure in a single group. The restored code passed a fresh check.
- [Independent review](CI_REVIEW.md). A missing exhibition lantern, a missing partition page, altered artifacts and inconsistent revisions exercised the error paths.
- [Workflow harness](measurements/05J-workflow.json). The local test parsed the YAML, syntax-checked the shell steps, ran the failure command and checked summary output. GitHub scheduling, remote installation, checkout and artifact upload remain unverified.

These results concern logic and simulated player travel. They do not establish a real device’s frame rate, memory headroom or rendering quality.
