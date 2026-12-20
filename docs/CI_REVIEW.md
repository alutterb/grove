# Can a failed game check be trusted?

The [independent review](measurements/ci_review.py) builds a temporary exhibition. It starts with a room called Hall and the following saved instructions.

```text
Check the world.
Expect a lantern named Dawn in Hall.
Keep at most 3 props.
```

The room initially has no lantern. Grove should report “No lantern named ‘Dawn’ in Hall.” A second run should report the same failure. Adding the requested lantern should make all three checks pass.

## Reproduce the review

From the directory containing `project.godot`, use Python 3 and Godot 4.8. Set `GODOT` to the executable path if needed. Choose a fresh report filename.

```sh
python3 docs/measurements/ci_review.py --report ci-review-local.json
```

The harness calls [the CI command](../tools/ci.py) as a separate process. It creates its own game, suite, backup and saved player data in a temporary directory. It checks that the project’s files retain their contents, the saved player data stays intact and the resulting artifacts omit the private test directory and the two artificial private markers.

## How to read the result

The [recorded review](measurements/05J-ci-review.json) covers 21 cases and 242 assertions. A passing review includes deliberate game failures. Exit codes below describe individual CI calls.

| Scenario | Expected outcome |
| --- | --- |
| The lamp is missing | Exit 1. The project is valid, but the named-object check fails. The automatically repeated report has the same bytes. |
| Replay that failure from the matching revision | Exit 0 means successful reproduction. The game result remains failed in JSON and JUnit XML. |
| Reuse the original output folder | Exit 2. Preserve the original evidence. |
| Change the report and insert a command, or truncate the report | Refuse both attempts. The command’s marker file must never exist. |
| Append one space to the XML, HTML or repeated game result | Refuse each modified bundle, even though the affected file can still be parsed. |
| Change the recorded Godot version, the code, the instructions or the saved game | Refuse each replay, even if the new code differs by only a comment. |
| Add the requested lantern, then try to reproduce a failure from its successful report | All three checks pass. The replay command refuses the successful report. |
| Request a missing lantern named `Dusk & Dawn <Study>` | The report displays the punctuation literally. An XML reader recovers the original name. |
| Supply an unsupported instruction, remove the suite or choose an absent starting room | Fail and reproduce each error. |
| Partition the repaired game, remove one referenced payload, then put it back | Pass, fail, pass. Restoring the payload restores the original input fingerprint. |

The review compares report fingerprints and checks JUnit test and failure totals against the JSON verdict. It tests accidental changes and malformed evidence. A fingerprint alone cannot establish who published the report. Use code from a trusted checkout. The separate [Git trial](GIT_CI.md) covers automatic dispatch on a local repository. Neither review establishes performance on a target device.
