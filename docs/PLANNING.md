# Plan and test a revision

A plan starts with the world already open in Grove. It has one approval, one disk write and one Undo, no matter how many instructions it contains. Every proposed change is visible before you apply it. Plans do not replace your project with an example.

Once a plan is applied, protect the trip in future revisions by adding `Complete Return Signal within 60 seconds.` to [Game checks](CHECKS_STUDIO.md). Plan tests protect the current draft. Saved checks can run again after later edits and on the [Git worker](GIT_CI.md).

## Start on the empty sky

1. Open `project.godot` in desktop Godot 4.8 and choose the **Grove** tab. If you are in the focused object editor, enter `Use full editing.`
2. Choose **Project → Plan & test · Return Signal**. This only fills the text box. Edit names, colors, locations or the time limit to change the proposal.
3. Click **Plan & test**. Grove checks the rules, then launches a private Godot player. The project stays editable after you choose **Revise** or **Discard**.
4. In **Plan**, select sentence 1. Its instructions depend on two objects, so the planner builds the route and objects first. In **Playtests**, choose **Return Signal** to inspect actual interactions. Select **All changes** to inspect the exact records.
5. **View in 3D** closes the board without committing. **Review plan and playtests** brings it back. **Apply** saves the tested version. **Undo** rolls back the entire revision.

The [editable request](../examples/return_signal.plan.txt) starts with the goal. Grove interprets “light” and “activate” as interactions. If you want a change of material, dialogue, a reward or another consequence, describe that separately.

> To complete Return Signal, light Sol, activate Pulse and return to Main. Build a one-way route from Main through Grove (oasis) to Pier (industrial). Place a gold lantern called Sol in Grove. Put a teal console called Pulse in Pier. Give Pulse a metal texture. Add a sign named Post in Main at (-2, 2). Set the text of Post to "Follow the light. Bring the signal home." Test Return Signal within 60 seconds.

![Godot plan review showing the requested goal](measurements/05J-goal.webp)

The outward path initially strands the player. The preview proposes two return passages on the new links, verifies the required sequence and reports the proposed repair. Add **Do not add return paths.** to forbid that repair. Grove will then stop if it cannot reach the objective.

## Control the planner in English

You can mix the following sentences with [ordinary Brief commands](BRIEFS.md) and the [English command guide](PHRASES.md). Name records explicitly for changes that depend on later sentences. A pronoun such as “it” refers to the current selection or the last successfully processed spatial object. An exact reference such as `props.post` resolves a duplicate display name.

| Instruction | Result |
| --- | --- |
| `Build a route from Main via Garden (lush) to Wharf (industrial).` | Create two-way links, reusing existing places. A one-way route starts with outward links only. |
| `In Garden, place a blue lantern called Dawn.` | Create a named record in the right room. Add coordinates for precise placement. |
| `To complete Inspection, light Dawn and return to Main.` | Require the specified events in order. |
| `Keep Post unchanged.` | Protect an existing record, even when the instruction comes last. |
| `Keep existing records unchanged.` | Allow additions while protecting all existing records and project settings. |
| `If edits conflict, use the last one.` | Use the last explicitly requested value for conflicting fields in execution order. Without this policy conflicts stop the proposal. |
| `Test Inspection within 30 seconds.` | Also test an existing goal. Use `Test refill.done.` for one named quest stage. |
| `Allow 75 seconds per playtest.` | Set a project-independent budget for this revision. Specific test instructions take precedence. |
| `If blocked, reposition Dawn.` | Permit a retry for this new prop only, in the same room. A successful repair must preserve every other field and pass all requested playtests. |
| `Do not add return paths.` | Keep one-way connections even if the player cannot return. Existing gates cannot be removed by automatic repair. |

Protections, priorities, tests and repair permissions apply for this request only. Repeat them in subsequent requests if they still matter. A failed or ambiguous instruction prevents a partial commit. The review lists tasks in build order with the original sentence numbers. A retry cannot silently override a conflicting value from a later sentence.

### Try a delivery instead

On a blank project, choose **Plan & test** and enter this paragraph.

> Please plan a one way path from Main via North Port (factory) to Amber Bay (sandy). Station an actor called Nova in Main at (1, 2). Make Nova say "Supply run?". Add a key named Sea Glass. Leave 2 Sea Glass in a pickup called Cache in Amber Bay. For the quest Refill, bring 2 Sea Glass to Nova for 12 XP. Have the player enter North Port, then pick up Cache and report to Nova to complete Delivery.

The quest creates acceptance and hand-in choices. Completion consumes the two requested items. The separate Delivery goal checks the route. Each objective starts from a fresh player state. The example does not set a default genre.

### Try a time limit that fails

Replace `60 seconds` with `1 second` in Return Signal. The abstract goal still has a route. The player exhausts the time budget and Apply is disabled. Choose **Revise** to change the request. Grove will not invent extra time. A physical blockage can trigger at most two relocation attempts when you explicitly name a new prop. A timed failure, unsupported action, moving actor or missing page will not trigger a move.

![A failed one-second rehearsal blocks Apply](measurements/05J-blocked.webp)

## Local model assistance

Choose **Plan + local AI** with a [local bridge](MODELS.md) running. No model weights or account are required for **Plan & test**. Structured sentences still use the offline compiler. Local inference is available for two specific tasks.

1. **Interpret a tour.** A short paragraph naming two to eight new places and one supported interaction in each can use the local destination extractor if structured English cannot start a plan. The model proposes an ordered list of locations from the request. Grove checks the place names, compiles additions and retains quoted dialogue from the author. It avoids sending the whole project. Unknown constraints can be missed, so compare the proposed records to the original paragraph.
2. **Delegate named edits.** Use `For Post, ask writing to Set the text to "A city of bells.".` or `For Dial, ask textures to Set texture to rust.` Specialist calls are run after the deterministic steps, against their exact named targets. A specialist may not delete, redirect, grant itself project-wide permissions or relax an author protection. Invalid record values can be retried up to twice per request. Unsupported roles, conflicts, and unauthorized edits stop the proposal.

Examples for separate blank projects follow.

> Take me on a tour. In Orchard, I want to light a blue lantern. Over in Harbor, let me operate a red console. Bring me back to Main.

> Build a route from Main through Alcove to Port. Place a sign named Post in Alcove. Put a console called Dial in Port. For Post, ask writing to Set the text to "A city of bells.". For Dial, ask textures to Set texture to rust. To complete Chimes, read Post, activate Dial and return to Main.

Review every task. Model-generated instructions cannot override protection or test settings. Longer open-ended designs, simultaneous free-form plot and level changes, and fidelity to arbitrary instructions remain experimental. Use the existing **AI team** mode for other kinds of work. Local models can vary even with identical prompts.

## Verification boundaries

- Each paragraph may contain up to 64 sentences and 16,000 characters, eight named model jobs and four physical objectives. At most 256 sentence attempts are made. Split longer designs into reviewed revisions. Keep a quote on one line.
- The planner validates the full project graph, checks reachable objectives and replays the game rules. An exhausted search budget stops planning. A newly created or directly changed goal and each final stage on a new or changed quest receive a physical test. An indirect change, such as moving a wall near an old goal, needs an explicit `Test` sentence for that route.
- Each physical test runs the desktop Godot player without a display, using real keyboard input, physics, collision checks and interactions. The default limit is 90 simulated seconds with a permitted range of 1–120, up to 80 logical actions and a separate 90-second wall limit per player process. **Cancel test** asks the current operation to stop. An outstanding model request must return before cancellation finishes.
- Each trial has its own temporary game and save area. The proof is checked against the draft, objective, engine and trace. Physical success does not prove visual quality, balanced difficulty, arbitrary combat, every route or target-device frame rates. Unsupported actions and failed movement block Apply in this mode. A blocked proposal may still be inspected.
- Full editing holds the complete world in memory. Large projects can pause during compilation. For one prop in a large project, [focused editing](FOCUSED_EDITING.md) has lower memory requirements. Save migration is a separate reviewed edit.

## Command line

From the project directory, run `godot --headless --no-header --script tools/direct.gd -- --mode plan --input examples/return_signal.plan.txt`. The JSON contains the draft token, changes, repair log and `design.planning`. Review the proposed changes. To commit, rerun the same command with `--apply` and its exact preview token. A changed request, draft or current revision invalidates the token. A failed physical test returns a nonzero exit without changing the file. For named specialists, add `--local qwen15.gguf` with a compatible configured local model.

See the [independent language trials](PLAN_TRIALS.md), [36-revision project](PLAN_LONG.md), [local-model trial](PLAN_LIVE.md) and [full test instructions](TESTING.md).
