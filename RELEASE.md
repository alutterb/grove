# Grove Studio CP10 · Release record

**Limited alpha, 19 December 2026.** Grove is a Godot 4.8 editor for making games in English. Start with an empty sky, select a single object or scene, preview a change and try the result. The first project needs no account. See [Start here](docs/CP10-Guide.html), [installation](docs/INSTALL.md) and the [full capability ledger](docs/CHECKPOINTS.md).

The desktop packages are unsigned previews. This source tree also includes the testing tools, the measurement history and earlier examples. No public repository, support inbox or user community is provisioned by the build scripts.

## What a tester receives

| Package | Checks on this build | Still required |
| --- | --- | --- |
| Linux x86-64 | Editor and game player verified, graphical welcome screen, new installation, relaunch, exported player and a profile with spaces and Unicode | Physical GPU, distribution across Linux environments, independent creators |
| Windows x64 | ZIP, launcher, executable architecture, official editor and player, notices and project files | Native launch, desktop shortcut, recovery, export and player trial |
| macOS Apple silicon | ZIP, launcher, ARM64 editor and player, application metadata, notices and project files | Native trial including system trust and exported app |
| macOS Intel | Same structural checks for x86-64 | Native trial on Intel hardware |

[Archive hashes](docs/measurements/10-package-audit.json) · [Packaged feature inventory](docs/measurements/10-package-content.json) · [Installed Linux pilot](docs/measurements/10-install-pilot.json) · [Installed UI](docs/measurements/10-media/installed.webp) · [Export trial](docs/measurements/10-standalone.json)

### Audit a release candidate

Use a clean copy of this exact release and Python 3.12. Put the four **original** Godot editor archives listed in [Install](docs/INSTALL.md) in a separate editors directory. Put the four Grove downloads in the adjacent release directory. The first command checks the ZIPs without executing or installing them. It compares the contents against the trusted source, upstream engine files and platform-specific release hashes. The second command builds and plays a Linux trial using the bundled editor. Run that command on Linux only and only with trusted files.

```sh
python3 packaging/verify_archives.py --editors ../editors --packages ../release
python3 packaging/check_linux.py ../release/Grove-Studio-CP10-Linux.zip
```

For one target, add `--host Windows`, `--host Linux`, `--host Mac-Apple-Silicon` or `--host Mac-Intel` to the first command. Preserve the archive’s SHA-256 with each trial. A matching checksum links a file to a particular release. It cannot establish who supplied the checksum. For source verification, see the [test procedure](docs/TESTING.md).

## Native trial record

Use a fresh system account or disposable machine. Start with the archive as a tester would receive it. Keep the operating system’s protections enabled. If the operating system blocks startup, record the message and leave that trial open.

- [ ] Record OS version, architecture, GPU, driver, window size, archive hash and the actual launch method. Omit names and account identifiers.
- [ ] Extract to a location with a space and a non-ASCII character. Verify that the launcher opens **Games** on Linux or the Welcome guide on Windows and macOS, and that the built-in world starts empty. Reopen by shortcut. Record any trust prompts.
- [ ] Follow [Firefly Grove](docs/WELCOME.md), change one object, play through the objective and close. Launch again and check that the change persists.
- [ ] Review a prior version and cancel. Confirm that nothing changed. Restore a previous version and then restore the latest. Use [the CP09 migration procedure](docs/RECOVERY.md) on a disposable copy of [Lantern Exchange](docs/measurements/09-demo/Lantern-Exchange.json) with its adjacent pages.
- [ ] Enter `Build a standalone game.` in English. Copy the whole resulting game folder to a second target machine without Grove installed. Verify launch, input, the objective, saving, loading, exit and the license files.
- [ ] Run the [three first-time creator tasks](docs/PLAYTEST.md) with different people. Keep separate results for time to first play, time to export, hints required, blockers and frame timing. The automation exercised these tasks with zero human participants. Its software renderer averaged 3.00–3.80 FPS at 960 × 600, so hardware performance is unqualified.

### Optional live plan trial

An eligible account owner who consents to using their plan should use a throwaway lantern scene and the [account instructions](docs/CP10-AI.md). Record permission denied, successful authorization, model listing, one content-free prompt and a proposed change to a single selected item. Review and apply, then sign out. Confirm a second account selection does not inherit the first account’s scene request or session. Verify a usage-limit message if encountered naturally. Never burn through credits to trigger it. Locally simulated failures already cover the limit path.

The protocol tests used test identities. The grant, service availability, model response quality and live sign-out still need a real session. Do not submit credentials, authorization URLs or project content as evidence.

### Before a wider launch

1. Resolve reproducible blockers and run the checks again on the exact files intended for distribution. Apply signing and notarization through the publisher’s own approved accounts. Recalculate release checksums after changes. Verify actual downloaded artifacts and update the package checks for any signature-related byte changes.
2. Publish reviewed source and download hashes together when the maintainer approves. Configure the supplied issue and discussion templates, a private disclosure route and an owner for moderation. Test the channels before advertising them. Follow [Support](SUPPORT.md), [Security](SECURITY.md) and [Community conduct](CODE_OF_CONDUCT.md).
3. Record the native, live-account and human results under G17. Close a task only with the corresponding evidence. Keep device budgets and broader game-scale qualification distinct. The [MIT terms](LICENSE) cover Grove and its runtime. Creators retain their original game content, subject to the rights in any material they use. Keep the [required credits](docs/LICENSING.md) with releases.
