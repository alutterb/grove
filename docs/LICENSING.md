# Selling a game made with Grove

**You keep your rights in your game.** Grove claims no ownership of your original work. You can sell your game, keep your project private and choose your own terms for your content. Grove and Godot charge no engine royalties under their MIT licenses. Neither requires you to publish your game source.

The [Grove MIT license](../LICENSE) covers the editor, runtime and Grove contributors’ original material in this distribution. You can use, change and redistribute them commercially. Preserve the copyright and permission notice when distributing copies or substantial portions, including the runtime in a game. Third-party components retain their own terms.

## What to ship

| Distribution | What to include |
| --- | --- |
| Standalone game | Keep `LICENSE` and `THIRD_PARTY_NOTICES.txt` beside the game. Review `ASSET_CREDITS.txt` when present and supply any additional required credits, license texts and source offers. |
| Game pack shared separately | Send the two notice files alongside the `.pck` and include the credits for your content. A player should be able to read the notices without unpacking game data. |
| Grove Studio, source or a fork | Keep the notices and the WordNet license with the semantic index. Retain original attributions and identify your own additions separately. Review licenses for any replacement binaries and new dependencies. |
| A standalone model or material | Check the source asset’s terms, including any restriction on redistribution outside a finished game. Keep the required attribution with the files. Review the [portable export manifest](PORTABLE_EXPORT.md) before sharing it. |

If you use an installer or store upload, check the installed copy. Where a platform hides loose files, make the full notices available in the game or its accompanying documentation. You can put your own terms in a separate file such as `GAME_LICENSE.txt`. Explain that the included components retain the rights granted under their respective licenses.

## Before you publish

1. **Review the assets in your actual build.** For each imported mesh, material, font, sound, recording or other contribution, retain the source, creator, license version, permission record and required credit. Check commercial use, modifications and redistribution. The supplied [mesh](FORGE.md) and [material](COATING.md) credit fields record what the author entered. They cannot verify permission.
2. **Check model and voice terms.** Review the provider or local model license, rights to inputs, and any consent needed for performers. The MIT license cannot guarantee that generated material is protectable, exclusive or cleared for a particular use. Check your storefront’s disclosure rules.
3. **Preserve the notices.** Keep any separate attributions required for your game, including text, links or modification statements. A launch screen credit is optional under Grove’s MIT license. An informal credit alone does not replace the actual notices.

## What the distribution contains

- **Godot 4.8 stable.** [THIRD_PARTY_NOTICES.txt](../THIRD_PARTY_NOTICES.txt) includes the Grove and Godot MIT texts, Godot’s full embedded attribution list, third-party license texts, FreeType and JPEG acknowledgments, the source location for the CA certificate bundle, and attribution for the Godot logo where present. The list covers the editor and multiple platforms. Some entries are unused in individual builds. See [Godot’s license](https://godotengine.org/license/) and [distribution guidance](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html).
- **WordNet 3.1.** Studio’s [optional search index](SEMANTIC.md) is derived from that database. The game pack excludes the index. Keep [the 3.1 notice and disclaimer](../tools/semantic/LICENSE.txt) with every copy or modification of the index. Preserve the source citation and observe the restriction on using the university’s name in advertising. See [Princeton’s citation guidance](https://wordnet.princeton.edu/citing-wordnet).
- **Grove examples.** The [Armillary sculpture](../examples/assets/README.md), [Filigree maps](../imports/Filigree/credit.txt) and procedural Studio designs are Grove examples available for reuse under the Grove license. Where you reuse these examples, keep the Grove notice.
- **Speech and optional tools.** The examples include rendered synthetic speech and timing data. [FFmpeg](https://ffmpeg.org/legal.html) and [Flite](https://github.com/festvox/flite) prepare new speech separately. The engine notices do not cover separately installed synthesis tools, external voices, model weights, Node packages or Python dependencies. If you distribute any of these, check the exact versions and their redistribution conditions.

## For maintainers

Check the notice file in a full source checkout with the [official Godot 4.8 stable](https://godotengine.org/download/archive/4.8-stable/) executable. Run this command from the project root.

```sh
godot --headless --script packaging/generate_notices.gd -- --check
```

The check reads the installed engine’s license data, the Grove license and the WordNet notice. It compares a fresh rendering with the distributed file without changing it. Use `--write` in place of `--check` to regenerate the file. Keep project-specific credits separate so that regeneration preserves them.

The generator in `packaging/generate_notices.gd` pins the official engine revision. The engine supplies 108 copyright records across 104 components and 19 third-party license texts. The generator also includes the audio pitch shift credit from [Godot’s source inventory](https://github.com/godotengine/godot/blob/6b1d9928daae3867beddb1110a99468b4b09cf34/COPYRIGHT.txt). That entry lacks a component label and is absent from the embedded list. If you change the engine, review its source, included libraries, attribution requirements and corresponding source locations before updating the generator. This check cannot establish rights to user content or additional dependencies.

This is release guidance. For uncertain rights or contracts, consult a qualified adviser in your jurisdiction.
