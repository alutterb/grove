# Grove · Build a game in English

Use `Remember decision tone: "The storm should feel welcoming."` to keep creative intent across sessions. Try `Recall project memory.`, `Trace impact of zones.main.` or `Review continuity.` on a line by itself. See [project memory](CONTINUITY.md), [bulk edits](SERIES.md), [dependency paths](IMPACT.md) and [English rehearsals](REHEARSAL.md).

Try `Import designs from Studio.zip.` in **English** from an empty project. Preview, apply and enter `Show collision of Arcade.` or `Apply leather material to the trim of Arcade with seed 18 and tiles 3.` You can also use `Import material from Filigree onto part Inlays of Arcade.` See [portable designs](PORTABLE.md), [material commands](COATING_ENGLISH.md) and [fitted collision](FITTED.md).

Use `Open the design workshop.` to inspect or adapt a model in 3D. Try `Build a design named Stool at (3, 4) by stacking four slim trim boxes named Legs then a wide body box named Seat.` Follow with `Create 12 copies of Stool named Row at (-6, -6) in 4 columns spaced 3 meters with seed 8.` See the [workshop](ASSEMBLY_STUDIO.md), [named part instructions](ASSEMBLY_ENGLISH.md) and [local modeling guide](ASSEMBLY_MODEL.md).

Choose **Plan & test** to give Grove a paragraph and walk a new objective before applying it. Open **Project → Plan & test · Return Signal** for [an editable example](../examples/return_signal.plan.txt). Add `Keep Post unchanged.` to protect an existing sign or `Test Return Signal within 60 seconds.` to set the time limit. See [planning a revision](PLANNING.md) for instructions and optional local models.

Open **Project → Voice study · Night Signal**, then apply the sample. In **English**, enter `Review performance for Signal.` to hear Mira. In the editor, try `Give Signal a surprised expression at 85 percent.` and review the proposed take before applying. The same recording works with either expression.

Use `Make Mira look curious at 55 percent.` for an actor, `Set Signal's expression intensity to 40 percent.` for a line or `Clear Signal's expression.` to use the speaker's default again. Choose neutral, happy, sad, angry, surprised, worried or curious. See [directing a performance](PERFORMANCE.md) and [speech timing](ALIGNMENT.md).

Open **Project → Texture study · Glaze Study** to try [texture streaming](TEXTURE_STREAMING.md). Press **E** facing Bloom. The center vase changes from cobalt to brass while the bottle keeps its blue glaze. The [Echo Kiln trial](SURFACE_TRIAL.md) adds travel and save restoration.

In full editing, paste these lines in **English** or **Brief**. Each setting also works alone and opts the project into streaming. Ask `Show texture atlas.` separately for the Studio meter and a list of shared materials. `Show texture stats.` controls the in-game display.

```text
Enable texture streaming.
Set the texture budget to 2 MiB.
Set texture resolution to 128 pixels.
Use 4 layers per atlas.
Stream textures within 24 meters.
Upload 1 texture per frame.
Set texture compression to Zstd.
Show texture stats.
```

Try `Use raw textures.` to skip pack compression, `Hide texture stats.` to remove the overlay, or `Disable texture streaming.` to remove these settings and use individual finishes again. `@atlas world: Give the texture budget 1536 KiB.` works in **AI team** with a configured local model. Object appearance stays under the surfaces specialist.

Try the [motion study](MOTION.md) for side-by-side previews, fitted bodies, reusable gestures, accessories and per-zone triangle budgets.
To edit one object in a large world, enter `Use focused editing.` and follow the [focused editing guide](FOCUSED_EDITING.md). Use `Use full editing.` to make changes across systems. Both views support English commands.

Use [world partitions](WORLD_PARTITIONING.md) to store large worlds in pages. **Project → Travel brief · Sky Post** demonstrates loading, travel and the in-game page monitor. Enter `Show partition stats.` in English to see reads and cache usage. Model streaming controls which objects appear on screen independently of page size.

In the **Grove** tab, choose **English**. Paste one instruction per line, click **Preview** and read the changes. **Apply** commits the whole batch. **Discard** leaves the project untouched. Press **Play** to test your last applied world.

English mode runs offline and recognizes the patterns below. Select **Local LLM** or **External** for open-ended descriptions. See [model configuration](MODELS.md).
For clocks, daylight, streaming, actor routines and faction responses, see [Living regions](LIVING.md). All these controls work in **English** and **Brief**.
For original meshes, materials, animation, voices, player builds and combat, see [Production walkthroughs](PRODUCTION.md).
For save slots, translated dialogue, world facts, audits and repeatable playtests, see [Campaign tools](CAMPAIGN.md).

Choose **Project → Landscape brief · Ridge House** for a hill, a lodge with a partition and a prop that changes when you reach it. Use **Project → Terrain and buildings** to inspect elevation, doors and mesh triangle counts. The [world building guide](WORLD_BUILDING.md) links the [terrain](TERRAIN.md), [architecture](ARCHITECTURE.md), [mesh detail](LOD.md), [navigation](NAV_TILES.md) and [specialist](SITE_ROLES.md) references.

**Project → World rules** lists active deadlines, witness rules, recipes, stock and pacts. For a working English brief combining all four systems, select **Project → Crafting puzzle · Prism Garden**. Each feature is optional. These guides include commands you can paste into the editor.

- [Timed objectives](DEADLINES.md) cover starting, pausing, resuming, failing and retrying a challenge.
- [Character memory](RESIDENTS.md) covers what actors witness, how trust changes, and which goal they pursue next.
- [Trade and crafting](EXCHANGE.md) covers currency, prices, stock, buyback, skill gates and inventory limits.
- [Faction relations](DIPLOMACY.md) covers signed links, alliances, conflicts and ceasefires.
- [Foot and hand contact](IK.md) covers static ground and reaching for a prop.
- [World facts](SEMANTIC.md) covers finding related terms and repairing a stale source.
- [Specialist configuration](SPECIALISTS-5B.md) covers how to limit a model to one of these changes.


## Build a puzzle with two connected areas

From **Project → New empty sky**, paste the whole block into **English**. The first goal opens a portal. A second goal starts when the gate opens. You can use the same event sequences in an exploration game, training exercise or RPG.

```grove
Name the game "Sun Clock"
Disable combat, inventory, journal and progression
Set the style of main to industrial
Add an oasis zone named Garden
Start in main at (0, 7)
Add a console named Dial at (1, 3)
Add an amber lantern named Prism at (-2, 0)
Add a portal named Lift at (0, -4) to Garden at (0, 7)
Add a sign named Sundial in Garden at (0, 2)
Set the text of Sundial to "The shadow points due north."
Add a goal named Synchronize: interact with Dial then use Prism
Set the label of step 2 of Synchronize to "Light the amber prism"
When Synchronize is complete set signal true
Require signal is true for Lift
Add a goal named Read the Sun [sun]: enter Garden then inspect Sundial
Require signal is true for sun
```

Apply, play and press **E** at the dial, prism, lift and sundial in that order. Try the lift first to check its lock. The project has no conversations, quests, enemies or items.

### Edit goals and optional systems

Use **Enable** or **Disable** with **combat**, **inventory**, **journal** or **progression**, individually or in a list. The first module command records the current settings of any unmentioned modules, including settings inferred from existing content. Later commands change only the modules you name. A goal that requires defeating an enemy needs combat enabled.

| Event | Target | Example |
| --- | --- | --- |
| Use an object | Prop | `interact with Dial`, `use Prism`, `activate it`, `inspect Sundial` |
| Arrive through a portal | Destination zone | `enter Garden`, `visit Garden` |
| Start a conversation | Actor | `talk to Vale`, `speak with Vale` |
| Take a pickup | Pickup object in the scene | `collect Cache`, `pick up Cache` |
| Win a fight | Enemy | `defeat Sentry` |

Create targets before referring to them. Join up to 128 steps with `then` or `→`. Only the next matching event advances a goal. A single interaction advances any one goal by at most one step, even if it emits several events. For example, use `enter Garden` alone to count arrival through the lift. Starting in a zone does not count as entering it. Plan one-time events such as pickups so players cannot spend them prematurely.

| Edit | Example |
| --- | --- |
| Refer to a selected object | `Add an objective called Test: activate it` |
| Replace all steps | `Set steps of Synchronize to use Prism then inspect Dial` |
| Change one step by number | `Set step 2 of Synchronize to use Prism` |
| Change what a player sees | `Set the label of step 1 of sun to "Take the lift"` |
| Add a step at the end | `Add step to sun: use Sundial` |
| Remove one step | `Remove step 2 from sun` |
| Gate progress | `Require signal is true for sun` |
| Set one-time effects | `When sun is complete set daylight true and set clock_ready true` |
| Remove conditions or effects | `Clear requirements for sun`, `Clear effects of sun` |
| Rename or delete a goal | `Rename sun to Solar Time`, `Remove goals.sun` |

Each **Require** or **When** line replaces that goal's previous conditions or effects. Combine clauses with **and**. See the choice conditions and effects below. A step keeps the display text it was given when you created it. If you rename the target, revise the step label separately.

## From an empty sky to a playable quest

Start a fresh world via **Project → New empty sky**. Export any work you want to keep first. Paste these lines together.

```text
Name the game "The Tollkeeper"
Set the style of main to desert
Set the theme to desert, PS2 graphics, philosophical
Add an industrial zone called Ridge
Start in main at (0, 7)
Add an actor named Vale at (1, 3)
Give Vale the role "Station keeper"
Make Vale say "One spare fuse for my pump, one for yours."
Add a key named Fuse
Add a pickup named Cache at (-2, 2) for 3 fuse
Add a portal named Lift at (0, -6) to Ridge at (0, 6)
Add a portal named Return in Ridge at (0, 10) to main at (0, -3)
Give Vale a fetch quest called First Light for 2 fuse and reward 25 xp
Let Vale unlock Lift in exchange for 1 fuse
```

Face Vale and press **E**. Accept the job, collect the cache, then speak with Vale again. Turn in two fuses for 25 XP and trade the last one to open the lift. Press **J** to inspect your journal.

The fetch quest creates two stages, gated choices and a completion line. The exchange appends another choice and adds a flag to the lift’s existing requirements. You supply the item source. Search for `first_light`, `vale_intro` or `lift` to inspect the results.

## Edit a single object

Continue with the same world. Select **+ Object** or create a placeholder with the first line below. If you already have an object selected, skip that first line.

```text
Add an object in main at (4, -2)
Make it a red rusty metal tower named Beacon
Scale it to 1.2
Rotate it by 20 degrees
Move it 2 meters north
Color it #d0813d
Give it a brushed metal texture
Add two red lanterns beside Beacon
Add a small wooden crate named Spares 3 meters behind Beacon
```

Relative placement uses world axes. A pair of lanterns flanks its reference two meters to the left and right. You can also use phrases like `Move Spares 3 meters east of Beacon`. The moved object adopts the reference’s zone. This placement is calculated once. Future moves are independent.

**It** refers to the selected record at the start of a request and usually follows the last record created or edited in that batch. When editing several records together, use names or IDs. Renaming changes only the display name. The placeholder above keeps its ID `object` when transformed. Pickups and portals have special links, so create them with their dedicated commands.

## Write your own branches

Run these lines after the first example. Here the Guild grants a one-time favor, adds a repair skill point and unlocks a console. Speaker text, player responses, conditions and outcomes are separate editable records.

```text
Add a faction named Guild
Make Vale a member of Guild
Add a console named Terminal in main at (-3, -1)
Require approval is true for Terminal
Set the text of Terminal to "The reader blinks. No pass."
Add dialogue listing for Terminal: "Ridge shift. Two workers required."
Add a quest named Night Watch [watch]
Add stage ask to watch: "Ask Vale to certify you."
Add final stage approved to watch: "Vale signed the work permit."
Add dialogue offer for Vale: "You worked the pumps before?"
Add dialogue permit for Vale: "Here's my stamp. Keep the keys dry."
Add choice "Are you hiring?" to vale_intro if watch is none then set watch to ask -> offer
Add choice "Will you sign my permit?" to vale_intro if watch is ask -> offer
Add choice "I know the valves." to offer if repair >= 1 and watch is ask then set watch to approved and set approval true and give 1 repair and give 2 rep with Guild and give 20 xp -> permit
Add choice "Later." to offer
Add choice "I'll take the shift." to listing if rep with Guild >= 2 and signed is false then set signed true and give 1 speech
```

The first line of dialogue for a speaker becomes their entry point. Use `Connect Vale to offer` to change that entry point. A response ends the conversation unless it names a next line after `->`. Create a line before referring to it. Choices refer to the original line ID even after its text changes.

| To express | Example |
| --- | --- |
| Start only once | `if watch is none then set watch to ask` |
| Require a stage and item | `if watch is ask and have 1 fuse` |
| Require an unset flag | `if signed is false` |
| Skill threshold | `if speech >= 2` |
| Reputation threshold | `if rep with guild >= 1` |
| Pay an item and set a flag | `then take 1 fuse and set power true` |
| Award XP or skills | `then give 10 xp and give 1 combat` |
| Trade reputation | `then give -1 rep with guild` |
| Restore health | `then heal 20` |
| Continue to another line | `-> offer` |

Use `and` for multiple conditions or effects. Every condition must pass. To express alternatives, add separate choices. The available skills are `repair`, `speech` and `combat`. A missing flag starts false. Use a unique flag name for each independent fact. The word `none` marks an unstarted quest. An isolated new quest gets a provisional `active` stage if you omit stages in that batch.

## Populate the next area

```text
Add an actor named Ade Reed [ade] in Ridge at (-2, 3)
Make Ade Reed patrol (-2, 3) and (-5, 1)
Give ade the role "Scout"
Give ade the dialogue "Past this flare, keep low."
Add a weapon called Rifle worth 24
Add an armor called Vest worth 4
Add a healing item called Wrap worth 30
Add a pickup named Armory in main at (-4, 2) for Rifle
Add a pickup named Locker in Ridge at (3, 4) for Vest
Add a drone named Sentry in Ridge at (1, -8)
Set the health of Sentry to 40
Set the range of Sentry to 7
Set the damage of Sentry to 9
Make Sentry drop 1 Wrap
```

The value on a weapon is base damage. On armor it reduces incoming damage. On a healing item it restores health. **Key** and **item** create inventory records for quest conditions or trading.

## Common revisions

```text
Set the text of permit to "I vouched for you. Don't make me regret it."
Set stage ask of watch to "Speak to Vale at the station."
Set the description of Ridge to "Wind turbines above a dry valley."
Set the theme notes to "Bright sun overhead. Rust on anything that moves."
Set the voice to wry
Set the mood to noir
Set the graphics to standard
Move Beacon to (6, -2) in main
Rename Beacon to South Tower
Give South Tower a wood texture
Remove its texture
Clear requirements for Terminal
Remove choice "Later." from offer
Remove Locker
```

## Vocabulary and limits

- **World** — Zone styles include `empty`, `desert`, `industrial` and `oasis`. Moods include `neutral`, `desert`, `horror`, `cozy`, `dreamlike` and `noir`. Graphics include `standard`, `ps2` and `pixel`. Voice and notes accept free text.
- **Scenery** — Choose `box`, `crate`, `rock`, `tree`, `lantern`, `tower`, `house`, `fence`, `sign`, `console`, `sphere`, `barrel`, `bridge`, `antenna`, `cactus` or `wall`. Use `portal` for travel and `pickup` for collection.
- **Materials** — Try `Give it a red brick texture` to set a tint and a finish together. Choose `plain`, `wood`, `stone`, `brick`, `metal`, `rust`, `cloth`, `marble` or `moss`. A tint can be a basic color name or a six-digit hex color.
- **Coordinates** — Positions are `(x, z)` in meters from −45 to 45 on each axis by default. With streaming enabled you can set world extent up to 1,024 meters in each direction. North decreases Z. Omit the position to use an open grid cell near the center. Check physical clearances in the preview. Specify `in Ridge` to target a zone explicitly. Otherwise the authoring context begins in the selected record’s zone or the starting zone. Adding a zone or specifying a start updates that context.
- **Names** — Add `[id]` after a display name to assign a permanent ID. Otherwise Grove derives it from the name. Use a letter first, then letters, numbers or underscores, up to 48 characters. Use a path like `props.lift` when names are ambiguous. Keep speaker IDs distinct across actors and props.
- **Writing** — Quote player choices with double quotes. Keep each instruction on one line. Use simple IDs in conditions and effects because words like `and`, `if` and `then` separate clauses. Avoid names with embedded location phrases such as “in Ridge”. English mode supports English verbs and accepts multilingual descriptive text. Start a comment with `#` on its own line.
- **Revisions** — Fix a rejected instruction and preview the whole batch again. Remove dependent choices or links before deleting a referenced record. Run **Check routes** and play the affected scenes after changes.

For a larger working story with mutually exclusive outcomes, see [the complete Last Relay script](../examples/last_relay.txt).

