# Connect ChatGPT or another AI provider

Grove projects work offline. With no provider connected, the prompt bar shows `No AI · offline commands` and runs [built-in offline commands](PHRASES.md). To use free-form prompts, click **AI setup** in the prompt bar, open **Project -> AI setup**, or click **AI setup** inside **Project -> Help -> Welcome guide**. With no AI connected, you can also enter `Connect ChatGPT.` or `AI setup.` and click **Preview** to open the same screen. Typing a command opens settings without authorizing an account.

| Option in AI setup | Where requests go | Requirements |
| --- | --- | --- |
| No AI (offline) | Your computer | Built-in [offline commands](PHRASES.md); no account or model |
| ChatGPT | OpenAI | Eligible ChatGPT Plus or Pro account, browser sign-in, and internet access |
| Claude | Anthropic, through the local bridge (`127.0.0.1:4389`) | Claude Console sign-in or API key, API credits, and the [running bridge](#use-claude-or-gemini) |
| Gemini | Google, through the local bridge (`127.0.0.1:4389`) | Gemini API key and the [running bridge](#use-claude-or-gemini) |
| Ollama | Local server (`127.0.0.1:11434`) | [Running Ollama with an installed local model](MODELS.md) |
| GGUF bridge | Local bridge (`127.0.0.1:4389`) | [Running `tools/bridge` with a local `.gguf` file](MODELS.md) |

## Connect your ChatGPT plan

1. Open **AI setup** and select the **ChatGPT** tab. Click **Continue with ChatGPT**. Your browser opens OpenAI's consent page. Review the account and requested permissions, finish sign-in, and return to Grove. Keep passwords, browser cookies, API keys, and callback URLs out of Studio and bug reports.
2. If you signed in without model permission, **Enable plan usage** appears. You can leave it off. Available models depend on your account and permissions. OpenAI documents eligible ChatGPT Plus and Pro accounts; Grove asks for no OpenAI or OpenRouter API key.
3. Click **Test connection** to refresh the model list without sending scene data. Pick a model from the menu. Click **Test one prompt** to send one small JSON check with no scene data; this uses one generation from your plan and leaves your current editor provider unchanged.
4. Click **Use ChatGPT plan**. In the editor, the prompt bar shows `ChatGPT · <model>` alongside a **Manage usage** button. Select an object and enter a prompt such as `Give this beacon the worn copper finish of a lighthouse that has weathered a century of salt spray.` Grove selects a specialist role for your selection and prompt, streams reply text into the prompt bar, and displays the proposed diff. To adjust the preview, click **Revise**, type `Use less green.` and press **Enter**. Grove sends the original request, current proposal and note to ChatGPT. Review the updated diff, then click **Apply** to save, **Discard** to cancel or **Revise** to make another change.
5. The selected model serves all specialist roles for that editor session. Each specialist receives its own instructions and scoped scene context. Check **Manage usage** before large sessions.
6. To return to offline commands, open **AI setup** and click **No AI (offline)**. To switch to a local backend, open the **Ollama** or **GGUF bridge** tab, test the connection, choose a model, and click **Use model** (or **Use grove.agents.json defaults**). To disconnect your account, click **Sign out** in the **ChatGPT** tab. After signing out, saved accounts appear by an eight-character label (`ChatGPT · <hash>`) alongside **Add another account**. Entering **Project -> Tools -> Focused editor** disconnects ChatGPT; choose **Project -> Full editor** to reconnect.

## Use Claude or Gemini

Grove reaches Claude and Gemini through the bridge in `tools/bridge`, which runs each provider’s official SDK. The SDK reads your sign-in or key on your computer. The editor never receives it, and Grove stores no credential.

1. Start the bridge from the project directory: `cd tools/bridge`, `npm install`, then `node bridge.mjs`. Add `--gguf` files to serve local models from the same bridge.
2. For Claude, run `ant auth login` in your own terminal. It opens your browser to sign in to the Claude Console. You create no key, and the bridge picks up the sign-in on the next request. Without the `ant` command, set `ANTHROPIC_API_KEY` to a Console key before you start the bridge.
3. Anthropic bills API use to the Console organization you sign in to, never to a claude.ai plan. Max, Ultra and Team plans include monthly API credits. Claim them on claude.ai under **Settings → Billing** (on Team, an owner uses **Organization settings → Billing**) and link the Console organization you sign in to. A plan links to one organization, and only Anthropic support can change it later. Free, Pro and Enterprise plans include no API credits.
4. For Gemini, create a key in [Google AI Studio](https://aistudio.google.com/apikey) and set `GEMINI_API_KEY` before you start the bridge. Google AI Pro and Ultra plans include monthly API credits for a paid key. Claim them in AI Studio.
5. In **AI setup**, choose **Claude** or **Gemini**, then **Test connection**. Grove lists the models your sign-in or key can use and sends no project data. It preselects `claude-opus-5-5` or `gemini-helium`. Choose **Use model**. The selected model serves all roles during that session.
6. Entering **Project -> Tools -> Focused editor** disconnects Claude and Gemini, as it does ChatGPT. Choose **Project -> Full editor** and choose the provider again.

Claude requests use adaptive thinking and ask for a readable summary of it. Gemini requests ask for thought summaries and set `store` to `false`. The bridge streams that reasoning in rows of its own, apart from the reply text. Grove applies nothing until you review the proposal.

Neither provider offers a sign-in that lets a third-party app such as Grove use a claude.ai or Google AI subscription itself. Anthropic’s [Sign in with Claude](https://platform.claude.com/docs/en/manage-claude/oauth-apps/sign-in-with-claude) shares identity only. Google’s [Ultra plan pilot](https://aistudio.google.com/docs/google-ai-plan-in-other-apps) covers seven named coding agents. Plan API credits are the permitted way to use a subscription with Grove. Grove never reuses another app’s sign-in or reads tokens that other apps store.

## Draft a game

With a model connected in **AI setup**, choose **Project -> Draft game from prompt...** and describe a short game in two to eight scenes. Name the places, the objects the player uses, and the goal in each scene. For instance, try `Open a museum at midnight. Read the caretaker's note in the courtyard. In a furnished gallery, inspect a sculpture and switch on the lights. End in a garden where the player finds a message under a lantern.`

Clicking **Preview** sends one streaming request to your configured model with your prompt and Grove's scene-drafting instructions. Grove starts from an empty world and sends no records from your current game. Reply text streams into the prompt bar while the model works; click **Cancel** to abort. Once the model finishes, Grove builds the scenes, assigns IDs, coordinates, portals, and goal rules, checks routes, and opens the review panel.

- Each scene becomes a **zone** selectable from the zone list above the viewport. A zone can contain a furnished room or outdoor objects and up to two character guides.
- Each zone gets one goal with one to four steps. Completing a zone's goal unlocks the forward portal to the next zone; return portals stay open. Click **Check routes** in the review to test goal logic, and click **Play** after applying to check walking and sightlines.
- **DRAFT NOTES** in the review lists any scene, item, or step Grove skipped or repaired. If one scene fails, Grove connects the surviving scenes in order; if a goal loses all steps, Grove adds an interaction with the first remaining object. **Discard** returns to your original scene and keeps your prompt for another try; **Cancel** exits draft mode.

**Apply replaces the current game.** Click **Undo** to restore your previous game. All drafted zones, rooms, furnishings, characters, and goals become ordinary Grove records: select any item in **SCENE** (for example a lantern), ask `Make it blue.`, confirm **Preview** changes only that object, and click **Apply**.

## Data, usage, and access

- Sending a prompt with ChatGPT active sends the assigned specialist's instructions, your prompt, and relevant scene records to OpenAI. Use a [local model](MODELS.md) or offline commands for private work you cannot share. Keep credentials and personal data out of prompts. Review each proposal before applying. Exported games contain no Studio login or ChatGPT code.
- Grove uses your browser's OAuth consent page and a temporary loopback callback on `127.0.0.1`. It requests identity, refresh, and plan permissions, verifies the ID token, and checks plan access. Session tokens stay in memory only. Disk storage at `user://grove_registration.cfg` holds a device identifier, client registrations, and hashed account identifiers. Reopening Godot requires signing in again. Clicking **Sign out** requests refresh-token revocation and clears the memory session; if revocation fails, disconnect the app in ChatGPT settings.
- Model discovery calls OpenAI's model list. Generation uses the streaming Responses API with `store` set to `false` (this setting makes no guarantee about provider retention). Grove requests text JSON proposals; it does not use hosted tools, image generation, or third-party subscriptions.
- With Claude or Gemini, Grove sends the same instructions, prompt and project data to Anthropic or Google. Google can use prompts sent with a free-tier Gemini key to improve its products. Use a paid key or local tools for work you cannot share.
- If you also use Claude Code and it warns that its own `/login` is expiring or has ended, run `/login` there first. Otherwise Claude Code can switch to the Console sign-in from `ant auth login` without asking and bill that organization.
- Your ChatGPT plan limits or available credits govern usage. If requests stop, click **Manage usage**. Grove does not fall back to an API key or another provider on failure. Each designer authorizes their own account. Before selling a hosted or paid editor built on this integration, confirm program requirements with OpenAI. Selling an exported standalone game without the editor integration is separate.

## Troubleshooting

| Symptom | Action |
| --- | --- |
| Browser cannot return | Use a browser on the same machine as Grove, keep Godot open, and retry if login timed out. |
| Could not verify a sign-in | Check your system clock and internet connection, then start a fresh sign-in. Do not share callback URLs. |
| Reauthentication requested or HTTP 401 | Open **AI setup**, click **Sign out**, select your account, and sign in again. |
| Permission denied or HTTP 403 | Check your account, workspace, and plan grant, or click **No AI (offline)** to continue offline. |
| Usage limit or HTTP 429 | Open **Manage usage** and wait for plan capacity to reset. |
| No models listed or invalid reply | Click **Test connection**, try **Test one prompt**, or switch to a local model. Failed proposals leave your scene unchanged. |
| Check the local Grove bridge on port 4389 | Start the bridge as described in [Use Claude or Gemini](#use-claude-or-gemini). |
| Sign in to Claude | Run `ant auth login`, or set `ANTHROPIC_API_KEY` and restart the bridge. |
| No API credits in the Claude Console organization | Buy credits in the Console, or claim your plan’s monthly credits for the organization you signed in to. If you linked your plan to another organization, run `ant auth login --profile <name>` and choose that organization. |
| Set GEMINI_API_KEY | Create a key in Google AI Studio, set the variable and restart the bridge. |

## Verification scope

Automated tests (`tests/plan_connection_test.gd`, `tests/creator_setup_test.gd`, `tests/model_stream_test.gd`, `tests/game_draft_test.gd`) cover the loopback callback, test identities, token validation, authorization failures, usage errors, streaming replies, model selection, one-prompt game drafting, and routing against test fixtures. Those tests use no real account or paid inference. Live sign-in, live ChatGPT inference, and live sign-out require a manual check with a disposable scene, recording only outcomes and omitting credentials and project data from shared reports.

Claude and Gemini ran through the real SDKs against mock servers only. No real sign-in, key or paid request was used. A live Claude request after `ant auth login`, a live Gemini request with a key and one reviewed edit from each remain release checks.

OpenAI documents current service rules in its [eligibility guide](https://developers.openai.com/siwc/quickstart), [open-source flow](https://developers.openai.com/siwc/token-sharing-open-source), [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [models and inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference), and [session guidance](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions).

For Claude, see Anthropic’s [authentication](https://platform.claude.com/docs/en/manage-claude/authentication) and [API credits for subscribers](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers) pages. For Gemini, see Google’s [API keys](https://aistudio.google.com/docs/api-key), [Google AI plans](https://aistudio.google.com/docs/google-ai-plans) and [Gemini API terms](https://aistudio.google.com/docs/terms).
