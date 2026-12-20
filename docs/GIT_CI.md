# Test each push on a private Git host

Grove can watch a local bare Git repository, check out each new revision of `main` and run the game's own English checks. A failed check gets an immediate replay and stays red even when the replay matches. The worker continues listening for the next fix. The host and worker can share one Linux machine. No remote account, model weights or outgoing Git connection are needed.

## Choose a trusted host

Use a dedicated, low-privilege Linux account with Git, Python 3, desktop Godot 4.8 and Node.js available. Set `GODOT` to an absolute executable path if the editor is missing from `PATH`. Run the monitor from the Grove project directory. Keep the entire Grove project at the root of the repository being checked.

**Only use repositories whose authors and code you trust.** `--trust-main` allows every new commit on this branch to run Python, Godot and test scripts as the worker's operating-system user. A separate checkout and home protect against accidental state sharing. They cannot contain hostile code. Give the worker no secrets, network access or sensitive mounts. Keep the bare repository, private results and editing directory separate. Use local storage with working POSIX file locks and atomic rename.

## Start with a local repository

If you already have a trusted bare host, substitute its absolute path below. To create a new private host, run the following in a shell on a machine with a local Grove Git working copy. Choose unused directories.

```sh
umask 077
git init --bare --initial-branch=main "$HOME/grove-host.git"
python3 tools/git_ci.py --repo "$HOME/grove-host.git" \
  --results "$HOME/grove-results" --trust-main --game-only
```

In your working copy, save the English checks in `world/checks.txt`. For a project with the optional Return Signal trip, try these two lines.

```text
Check the world.
Complete Return Signal within 60 seconds.
```

Commit the project, including `world/game.json`, the checks and any referenced partition pages. Verify the files you intend to commit. Keep credentials, local model files, backup worlds and generated logs out of Git. From another shell, push the committed revision to the local host.

```sh
git push "$HOME/grove-host.git" HEAD:refs/heads/main
```

The monitor polls the exact `refs/heads/main` reference every three seconds. It never installs receive hooks. A new profile checks the current tip first. Subsequent updates walk new first-parent commits oldest first, including changes accumulated during a test or while the worker was stopped. This assumes linear updates to `main`. A branch rewritten or deleted between polls may leave intermediate tips unseen. Stop with Ctrl+C.

| Setting | Effect |
| --- | --- |
| `--game-only` | Check the committed game under the `game` profile. |
| Omit `--game-only` | Also run Grove’s engine regression suite under the separate `full` profile after game checks pass. |
| `--once` | Process outstanding revisions and return the tip status. A cached result is reused. Exit 0 means pass, 1 means test failure and 2 means setup or worker error. |
| `--poll-seconds 5` | Check for a new revision every five seconds. |

## Inspect a failure

Each completed job has a dedicated `<results>/<profile>/<commit>/` directory. Open `job.json` for the commit and outcome, `console.log` for the local log and `report/` for the CI summary, game checks, JUnit XML and any replay evidence. `latest.json` points to the **last completed** revision. Check the commit ID against the host tip before relying on it. Results can contain game text and diagnostics. Keep them private.

A lock permits one worker per profile and output folder. The worker publishes by renaming a staging directory after a complete run. It checks evidence fingerprints before reuse and never replaces a completed job. This detects accidental changes. Files remain writable by the account owner. A setup error stops the worker and leaves its incomplete job in a hidden `.pending-…` folder for inspection. Fix the environment and restart. Each job is limited to one hour. Use a fresh results directory to rerun a revision on a different machine or runtime.

## Recover the exact inputs

The evidence contains data. Preserve the matching source separately in trusted Git storage. You can make a private backup of the current host tip before pushing a fix. Verify the tip is the failing commit first. This example requires a new bundle filename. A bundle contains code and may include game history, so store it securely.

```sh
git --git-dir="$HOME/grove-host.git" rev-parse refs/heads/main
git --git-dir="$HOME/grove-host.git" bundle create "$HOME/grove-before-fix.bundle" refs/heads/main
```

After the fix, restore the original in a separate directory. Use the failed job’s full commit ID in place of `FAILED_COMMIT` and the appropriate profile.

```sh
git clone --branch main --no-checkout "$HOME/grove-before-fix.bundle" "$HOME/grove-recovery"
cd "$HOME/grove-recovery"
git checkout --detach FAILED_COMMIT
python3 tools/ci.py --replay "$HOME/grove-results/game/FAILED_COMMIT/report" \
  --output "$HOME/grove-recovery-evidence"
```

A matched replay exits successfully because reproduction worked. The original game still fails its required check. Read `summary.json` for both fields.

## Reproduce the checkpoint trial

```sh
python3 docs/measurements/git_ci_trial.py --report git-trial-local.json
```

The [trial](measurements/git_ci_trial.py) creates a temporary bare Git host, a separate author clone and a live [worker](../tools/git_ci.py) on one machine. It builds Return Signal through the English planner in a private blank project. The first push gives the player one second. A correction is deliberately left uncommitted in the author clone. The worker tests the pushed version, records a timeout after 60 physics ticks and reproduces it. The next push changes only the deadline. The same trip finishes after 949 ticks under a 60-second budget.

The test restores the previous revision from a separate Git bundle and replays its original failure after the fix. It checks the corrected clone, prior reports and host hooks stayed intact. The temporary repository, bundle and working directories are removed. The JSON records fingerprints and results. This exercise covers automated local Git pushes with the game-only profile. External hosted services, production hardware and queue load need their own evidence.

