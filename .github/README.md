# Grove Studio

**Build a game in Godot, one English instruction at a time.**

Start with an empty sky. Add a lantern, give it a purpose and play the scene. Select the lantern later and change just its material or behavior. Grove shows you the proposed changes before it saves them.

[First game](../docs/WELCOME.md) · [English commands](../docs/PHRASES.md) · [Connect a model](../docs/CP10-AI.md) · [Engine examples](../README.md) · [Contribute](../CONTRIBUTING.md)

![The Grove Studio guide with editable instructions and a live preview of Firefly Grove](../docs/measurements/10-media/welcome.webp)

## Run from source

1. Download this repository as a ZIP and extract it, or clone it with Git. The checkout includes sample worlds, game packs and recorded tests.
2. Import [project.godot](../project.godot) in the [standard Godot 4.8 editor](https://godotengine.org/download/archive/4.8-stable/). Open the project and select **Grove**.
3. Choose **Open empty sky**. In **English**, paste the following instructions. Choose **Preview**, review the changes, then **Apply** and **Play**.

```text
Name the game Firefly Grove.
Set the style of Main to oasis.
Set the mood to cozy.
Add a pink tree named Blossom at (-3, -2).
Add a teal tree named Fern at (3, -3).
Add a teal lantern named Beacon at (0, 0).
Add a goal named First light: use Beacon.
```

Move with **WASD**. Look at Beacon and press **E** to complete the goal. Stop the game, select Beacon and enter `Give it a gold metal finish.` Preview the change and check that the two trees and the goal are still there.

| Try another genre | What changes |
| --- | --- |
| [Tin Orchard](../examples/first_games/tin_orchard.txt) | Combine two ingredients to transform a garden |
| [Paper Moon](../examples/first_games/paper_moon.txt) | Give one letter two endings and remember the choice |
| [Bell Sprint](../examples/first_games/bell_sprint.txt) | Race uphill, cross a bridge and retry after a timeout |

Each [starter game](../docs/FIRST_GAMES.md) uses built-in English commands and works offline. For broader prompts, choose **Guide → AI setup**. Local options include Ollama and a GGUF bridge. The optional ChatGPT plan connection is experimental and sends relevant project data to OpenAI. Its protocol tests used simulated accounts. Keep private material local.

## Explore the engine

| Goal | Start here |
| --- | --- |
| Change the editor or a specialist | [Godot plugin](../addons/grove/) · [Specialist configuration](../grove.agents.json) |
| Understand how a game runs | [Runtime](../runtime/) · [Examples](../examples/) |
| Protect your work | [Backups and recovery](../docs/RECOVERY.md) · [Save migration](../docs/MIGRATION.md) |
| Build and share | [Standalone player templates](../docs/STANDALONE.md) · [Package Studio](../docs/INSTALL.md) |
| Reproduce the tests | [Verification](../docs/TESTING.md) · [Test source](../tests/) · [Capability ledger](../docs/CHECKPOINTS.md) |

## CP10 · Limited alpha

Linux passed an install, edit, export and standalone launch. Native Windows and Mac trials, physical GPU measurements, independent playtests and live account testing remain open. Read the [release record](../RELEASE.md) before distributing builds.

Grove’s editor and runtime use the [MIT license](../LICENSE). You keep your rights to your own game. Preserve the [third-party notices](../THIRD_PARTY_NOTICES.txt) and check the [distribution guide](../docs/LICENSING.md) for content you add.

[Get help](../SUPPORT.md) · [Report a security concern privately](../SECURITY.md) · [Community conduct](../CODE_OF_CONDUCT.md)
