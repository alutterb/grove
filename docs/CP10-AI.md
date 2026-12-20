# Choose how Grove understands you

Every project works offline. Grove understands the [documented commands](PHRASES.md) without an account. For free-form prompts, open **Project → AI setup** in the full editor. Grove sends prompts to the model you choose there.

| Route | Where your request goes | What you need |
| --- | --- | --- |
| English | The editor on your computer | The built-in command vocabulary |
| ChatGPT plan · preview | OpenAI, for eligible text requests | Your own eligible account, permission for plan usage and internet access |
| Ollama or GGUF bridge | A model server on this computer | A running [local service and model](MODELS.md) |

## Connect your own ChatGPT plan

1. In **AI setup → ChatGPT plan**, choose **Continue with ChatGPT**. Your system browser opens OpenAI’s authorization page. Review the account and the requested permissions. Return to Grove after completing consent. Do not paste passwords, browser cookies, API keys or sign-in links into Studio or a bug report.
2. **Enable plan usage** appears if you signed in without permission to run a model. You can leave it off. The model list depends on the account and permissions. OpenAI documents eligible ChatGPT Plus and Pro accounts. Grove never asks for a separate OpenRouter or OpenAI API key.
3. **Test connection** refreshes that list without sending project data. Choose an available model. **Try one prompt** optionally asks it for a tiny JSON reply. This uses one generation from your plan without sending a scene. It leaves the editor’s previous provider in place.
4. Choose **Use ChatGPT plan** and check the model name under the prompt box. Select an object and ask `Give this beacon the worn copper finish of a lighthouse that has weathered a century of salt spray.` Choose **Preview**, review the proposed changes, then choose **Apply** or **Discard**.
5. To work offline, choose **No AI (offline)** in **AI setup**. For local AI, choose the model in **Ollama** or **GGUF bridge** and choose **Use model**. For a full disconnect, choose **Sign out** in AI setup. After signing out, choose a saved account by its eight-character label or select **Add another account** and continue.

## Draft a game

Choose **Project → Draft game from prompt...** and describe a short game in two to eight scenes. Name the places, the objects the player uses and the goal in each scene. For instance, try `Open a museum at midnight. Read the caretaker's note in the courtyard. In a furnished gallery, inspect a sculpture and switch on the lights. End in a garden where the player finds a message under a lantern.`

**Preview** sends one request to the model in **AI setup**. It includes your prompt and design instructions. Grove starts from an empty world and leaves the current game out of the request. You can watch the reply arrive. Review starts once the model finishes and Grove checks the routes.

- Each scene becomes a **zone**. Use the zone list above the viewport to switch places. A zone can contain a furnished room or outdoor objects and characters.
- Each zone has a goal with one to four steps. Use objects or talk to characters in order to open the next portal. Return portals stay open. **Check routes** tests the goal logic. Use **Play** after applying to check walking and sightlines.
- Review lists anything Grove skipped. If a scene fails, Grove connects the remaining scenes in order. If a goal loses every step, Grove proposes an interaction with the first remaining object. **Discard** keeps the prompt for another try. **Cancel** leaves the draft prompt.

**Apply replaces the current game.** Use **Undo** to restore it. To refine the draft, select a zone, goal, character, room or furnishing in **World** and describe a change. For example, select the lantern and ask `Make it blue.` Check that **Preview** changes only the lantern, then choose **Apply**.

## Data, usage and access

- Grove sends the selected specialist’s instructions, your prompt and relevant project data to OpenAI when you request cloud inference. A large brief can include multiple scene records and project guidance. Use local tools for private work you cannot share. Keep credentials and personal data out of prompts. Review each model proposal before applying. Exported games have no dependency on a Studio login.
- This free open-source desktop client uses the browser’s OAuth consent page and a temporary loopback callback. It requests identity, refresh and plan permissions. It verifies the sign-in and checks plan access separately. Grove holds session tokens in memory. It retains a device identifier, client registrations and their hashed account identifiers in local user data at `user://grove_registration.cfg`. Reopening Studio requires sign-in. Signing out requests refresh-token revocation and clears the local session. If revocation cannot be confirmed, disconnect the app in ChatGPT settings.
- Model discovery uses OpenAI’s model list. Generation uses the streaming Responses API with `store` set to `false`. This setting alone makes no guarantee about provider retention. Grove requests text proposals. This integration does not include hosted tools, image generation or arbitrary third-party model subscriptions.
- Plan limits or available credits apply. If requests stop, check **Manage usage**. Grove does not switch to a metered API key or another provider on failure. Each creator authorizes their own access. Before selling a hosted or paid editor based on this integration, confirm the appropriate program with OpenAI. Selling a standalone game exported without the integration is separate.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| Browser cannot return | Use a browser on the computer running Grove. Keep the editor open. Retry if the login timed out. |
| Could not verify a sign-in | Confirm your computer clock and connection. Start a new sign-in. Never share the callback URL. |
| Reauthentication requested or HTTP 401 | Sign out first, then select your account and sign in again. |
| Permission denied or HTTP 403 | Check the account, workspace and plan grant. You can continue in English. |
| Usage limit or HTTP 429 | Check the usage screen and wait for availability. |
| No models or an invalid response | Refresh the model list, try the optional single prompt or switch to local tools. A failed proposal should leave your design unchanged. |

## Verification boundary

CP10 exercised the browser callback on loopback, test identities, signature checks, authorization failures, token handling, usage errors, streaming replies, model selection and proposal routing with test data. No real account or paid request was used. A successful live sign-in, model request, reviewed edit and sign-out remain release checks. For that trial use a disposable game, record only the outcome, and omit all credentials and project data from shared reports.

OpenAI’s [eligibility guide](https://developers.openai.com/siwc/quickstart), [open-source flow](https://developers.openai.com/siwc/token-sharing-open-source), [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [models and inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and [session guidance](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) describe current service requirements.
