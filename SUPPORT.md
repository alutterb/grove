# Getting help with Grove

For first-time setup and walkthroughs, see [README.md](README.md) and the [Welcome guide](docs/WELCOME.md). For a structured ten-minute trial, see the [playtest guide](docs/PLAYTEST.md). If you hit an issue inside a standalone game you downloaded or bought, contact that game's creator first with the game title and build details.

## Prepare a bug report in Studio

1. Open **Project -> Help -> Bug report** (with no AI connected, you can also enter `Report a bug.` in the prompt box and click **Preview**).
2. Fill in the four template sections: **What I wanted to do**, **Steps to reproduce**, **Expected**, and **Actual**. Check **Include OS, CPU architecture, and renderer** if you want system lines added.
3. Review the **Report text** box, then click **Copy report** to copy it to your clipboard. Grove does not upload reports.
4. Paste the text into a local editor and strip any personal names, private file paths, OAuth callback URLs, account details, model replies, or unreleased scene content. Inspect screenshots for other windows or notifications.
5. Note which provider was active (offline commands, ChatGPT, Claude, Gemini, Venice, Ollama, or GGUF bridge), whether you used the full editor or Focused editor, and how often the issue occurs. If Studio fails to open, state the last visible step and your operating system.

Back up your project before reproducing an issue that might affect saved files, or use a disposable copy. Many movement issues reproduce with a single ramp, deck, and character.

## Where to send your report

| Need | Channel |
| --- | --- |
| Unexpected behavior or crash | Bug report in the project's issue tracker, if available |
| New capability | Feature request with one example prompt and the expected diff |
| Design help or clarifying a diff | Question in the project's discussion area, if available |
| Private playtest debrief | Private channel agreed with the person who invited you |
| Vulnerability, exposed secret, or private file | [Security policy](SECURITY.md) |
| Harassment or abusive conduct | [Code of conduct](CODE_OF_CONDUCT.md) |

If no public tracker is available, send your reviewed report to the person who supplied your copy. Keep keys, model weights, complete project archives, player saves, and raw logs out of public posts.

See [Local models](docs/MODELS.md), [AI setup (ChatGPT, Claude, Gemini, Venice)](docs/CP10-AI.md), [Check the game after an edit](docs/CI.md), and [Licensing](docs/LICENSING.md) for setup and distribution details.
