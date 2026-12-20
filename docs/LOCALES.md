# Localized dialogue and conditional lines

A dialogue node can show a different line, speaker, voice and set of translated labels when the world changes. All versions share the original choices, conditions, effects and destinations. These settings are optional and work with combat, inventory, progression and the journal disabled.

## Try a two-person conversation

In an empty world, open **Brief**, preview the following text and apply it.

```grove
Disable combat, inventory, journal and progression.
Add an actor named Ada at (-1, 4). Rig Ada as a traveler. Give Ada a bright voice.
Add an actor named Sol at (1, 4). Rig Sol as a pilot. Give Sol a calm voice.
Set dialogue language to es-MX. Set source language to en. Set dialogue audio to original.
Add a line named Welcome for Ada: "Will you raise the flag?"
Add a choice "Raise it" to Welcome if ready is false then set ready true -> Welcome.
Add a choice "Lower it" to Welcome if ready is true then set ready false -> Welcome.
Add a choice "Leave" to Welcome.
Translate Welcome into es as "¿Subes la bandera?"
Translate speaker of Welcome into es as "Ana".
Translate choice "Raise it" of Welcome into es as "Subir".
Translate choice "Lower it" of Welcome into es as "Bajar".
Translate choice "Leave" of Welcome into es as "Salir".
Translate choice "Leave" of Welcome into es-MX as "Hasta pronto".
Translate Welcome into zh-Hant as "要升旗嗎？"
Add variant Return to Welcome spoken by Sol when ready is true: "The tower has your signal."
Give variant Return of Welcome a deep voice.
Translate variant Return of Welcome into es as "La torre recibió tu señal."
Translate speaker of variant Return of Welcome into es as "Soleil".
Translate choice "Lower it" of variant Return of Welcome into es as "Bajar la bandera".
```

Choose **Project → Prepare voices** for the English recordings. See [SPEECH.md](SPEECH.md) for the local FFmpeg Flite setup. You can also try the dialogue silently.

1. Press **Play**, face Ada and press **E**. The displayed name is Ana. Spanish supplies the question, and the more specific Mexican Spanish translation supplies *Hasta pronto*.
2. Choose *Subir*. The original action sets `ready` and revisits Welcome. Sol takes over as Soleil with a deep voice. The same node now offers *Bajar la bandera*.
3. Press **F5**, choose *Bajar la bandera*, then press **F9**. Sol's branch returns. Loading a conversation restarts its recording from the beginning.
4. Leave the conversation with **Esc**, then press **Esc** again to pause. Click **Dialogue language** to cycle through the source, the configured language and the translations available in the project. The next conversation uses that selection. The project default applies at startup.

## Edit the script

In **English**, enter one command per line. Repeating a translation for the same field and language replaces it. After changing a spoken script, prepare the voices again.

```grove
Set variant Return of Welcome to "The ferry captain saw your signal."
Translate variant Return of Welcome into es as "El capitán vio tu señal."
Reset voice of variant Return of Welcome
Set dialogue language to es
```

| Request | Result |
| --- | --- |
| `Set source language to en` | Identify the original script's language. The default is English. |
| `Set dialogue language to zh-Hant` | Set the startup subtitle language. A project without this setting uses its source language. |
| `Set dialogue audio to silent` | Skip dialogue recordings for the entire project. Use `original` to restore them. |
| `Give variant Return of Welcome a warm voice` | Override the profile for this line only. The speaker's pitch, speed and volume still apply. |
| `Reset voice of variant Return of Welcome` | Use the speaker's normal profile. |
| `Clear translations of variant Return of Welcome` | Remove the alternate's translated text, name and choice labels. |
| `Clear translations of Welcome` | Clear base translations and keep the alternate's translations. |
| `Remove variant Return from Welcome` | Delete that alternate, including its translations and voice override. |
| `Reset localization` | Restore project defaults while keeping the dialogue content. |

## Resolution rules

- Each node accepts up to 32 ordered variants with unique IDs. The first matching condition wins. Omit `spoken by Sol` to keep the node's speaker. Conditions use the existing flag, item, quest, skill and reputation checks. Remove and re-add a variant to change its conditions or speaker.
- Each base line and each variant can have up to 64 translation bundles. Grove accepts two- or three-letter language codes with an optional script and region. For `zh-Hant-TW` it tries `zh-Hant-TW`, `zh-Hant`, `zh` and then the original. The source locale always uses the source script.
- Missing translations fall back per field. An untranslated alternate uses its own original text. It can inherit a translated speaker name when the speaker is unchanged. A variant's choice labels override the node's labels. Use an exact, unique source choice label to identify each translation. Clear the relevant translations before deleting or renaming a translated choice.
- Translated dialogue and alternate lines allow up to 4,000 characters each, speaker names 100 and choice labels 300. Choice order and hidden-choice indices stay intact. Use separate dialogue nodes for different actions or destinations.

## Scope and verification

Supply the translated text yourself. This feature covers dialogue subtitles, speaker display names and response labels. Other interface text and role descriptions retain their original wording. Check font coverage on your target platform. Audio uses the source script and English Flite voices. For a non-English source you can use `Set dialogue audio to silent`. Subtitle changes reuse the existing recording. Export prepares every voiced branch, including ones that are inactive when the game starts.

Run `python3 tools/verify.py --only locale_test` from the project root. The test builds this brief, revises one line, plays both branches, switches languages in Pause and reloads a saved conversation. With FFmpeg Flite it also verifies the active recording, mouth movement and subtitle progress after reload, then replays the packed revision after clearing the generated cache. The report identifies a skip when synthesis is unavailable.
