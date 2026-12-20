# Contributing to Grove

A small reproducible example, a clearer sentence in the guide or a test that catches a broken route is a useful contribution. Start with the [CP10 guide](docs/CP10-Guide.html) or [playtest guide](docs/PLAYTEST.md). Follow the [code of conduct](CODE_OF_CONDUCT.md).

## Report a problem or propose an idea

Search existing issues and discussions where available. [Support](SUPPORT.md) explains how to copy and review a local report. Send security concerns [privately](SECURITY.md).

For a feature, describe what a creator should be able to ask for, which object or scene is selected, and what should change. State what should stay untouched. For example, a request to move a platform should specify what happens to actors standing on it. A second example in a different genre helps show which rules belong in the engine.

## Work on a change

1. Use a clean, trusted source checkout and a spare project. Keep private worlds, recordings, credentials, weights, editor caches and generated builds out of your patch.
2. Open `project.godot` in desktop Godot 4.8 stable. Try your example in Grove. Distinguish a problem in the offline English parser from one in a model’s proposal or the runtime.
3. Keep the change focused. For an authoring feature, include the English request, preview, applied result and a regression check. For saved data changes, test an older project and document migration behavior.
4. Use the smallest relevant test group. The [verification guide](docs/TESTING.md) covers optional dependencies, live models and larger suites. The [game checks guide](docs/CI.md) covers a specific saved world.

With Python 3 and `godot` on the command path, run the Studio test from the project root.

```sh
python3 tools/verify.py --only studio_test
```

The runner discovers `tests/*_test.gd`. New tests should print a summary containing `checks` and exit with a nonzero status on failure. Keep automated cases repeatable without a paid model. Describe any optional live-model trial separately.

## Share your work

If pull requests are available, summarize the user-visible change, the reproduction steps, what you ran and any untested platforms. For visual changes, use a cropped screenshot of a disposable example. Otherwise share a small patch through the channel agreed with the maintainer.

Submit only material you have the right to contribute under the [MIT license](LICENSE). Preserve applicable third-party notices and document the source and terms of new dependencies or assets. Review [licensing](docs/LICENSING.md) before including samples. Your game project can stay private.
