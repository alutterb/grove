# Contributing to Grove

Reproducible bug examples, clearer docs, and tests that catch broken routes are all welcome contributions. Start with [README.md](README.md), [Place and edit objects](docs/ROOMS.md), or the [playtest guide](docs/PLAYTEST.md), and follow the [code of conduct](CODE_OF_CONDUCT.md).

## Report a problem or propose a feature

Check existing issues and discussions first. [SUPPORT.md](SUPPORT.md) shows how to prepare and sanitize a local bug report. Send security reports via [SECURITY.md](SECURITY.md).

For feature requests, name what the designer asks for, which record or scene you select, what should change, and what should stay untouched. For instance, a request to move a platform should specify what happens to characters standing on it. Adding a second example in a different genre clarifies which rules belong in the engine.

## Develop and test a change

1. Work in a clean checkout and a spare project. Keep private worlds, recordings, credentials, model weights, editor caches, and build outputs out of your commit.
2. Open `project.godot` in desktop Godot 4.8 stable and test your scenario in Grove. Identify whether a bug happens in offline commands, a connected model's proposal, or the game runtime.
3. Keep each change scoped. Authoring changes need the request, preview diff, applied state, and a regression test. Format changes need migration tests against an older world and updated docs.
4. Run the smallest relevant test group first. See [Verification and tests](docs/TESTING.md) for optional dependencies, live local models, and scale suites, and [Check the game after an edit](docs/CI.md) for saved world checks.

With Python 3 and `godot` on your `PATH`, run the Studio suite from the project root:

```sh
python3 tools/verify.py --only studio_test
```

`tools/verify.py` discovers `tests/*_test.gd`. New tests must print a summary containing `checks` and return a nonzero exit status on failure. Keep default tests repeatable offline without paid models, and document optional live-model checks apart from the offline suite.

## Submit your work

In your pull request, state the user-visible change, reproduction steps, commands you ran, and any platforms you did not test. Use cropped screenshots of disposable scenes for visual changes.

Contribute only material you have the right to license under the [MIT license](LICENSE). Keep third-party notices intact, document the source and license of any new dependencies or assets, and review [docs/LICENSING.md](docs/LICENSING.md) before adding samples. Your own game projects can stay private.
