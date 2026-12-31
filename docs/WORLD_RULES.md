# World rules · Checkpoint 05B

Grove opens to an empty sky. Start from an individual object or compose a game from short English instructions. In the preview, select **World rules** to inspect the proposed revision before you apply it. Select a deadline, person or station to inspect the corresponding record. **Check routes and rewards** opens the campaign audit. Press **Discard** to leave the saved design as it was.

## Try one change at a time

[Preview Prism Garden](BRIEFS.md#preview-a-sample-brief) using `examples/prism_garden.brief.txt` and choose **Apply**. Try each row independently, using **Undo** between experiments. The [source brief](../examples/prism_garden.brief.txt) contains the entire game, including its meshes, colors and world settings.

| Type in English | Change to look for |
| --- | --- |
| `Give Bloom a deadline of 6 seconds.` | The window shrinks from twelve seconds to six. Use the kiln to start it. Crafting menus freeze time. |
| `Set Iris's witness radius to 2 meters.` | Iris can no longer see the satchel pickup. The trade stays locked. The change makes the goal unreachable from a fresh start. Inspect the route warning and undo it. |
| `Set the inventory cap of Shard to 1.` | The shop refuses a second shard. The kiln still needs two, so the brief no longer has a complete route. |
| `Stock Iris with 2 Shard at 1 Petal each.` | The purchase leaves two petals in the pack instead of consuming four. |
| `Set Equinox's alliance threshold to 4.` | Dawn receives six points and Dusk receives three. Bloom still completes, but the flower stays copper because the second group misses the threshold. |

Design revisions and player saves are separate. **Apply** updates the world. To test a new design, start **Play** again. Changing a stored timer, actor decision rules or starting stock can change what existing saves mean. The [migration checks](MIGRATION.md) refuse incompatible carry-over.

## Make it your own

| Design question | Supported controls |
| --- | --- |
| What can happen before a timer runs out? | [Timed objectives](DEADLINES.md) can wait for an object, pause, fail, restart or complete. Failure and restart can set flags or quest stages. Retrying leaves unrelated inventory, pickups and decisions intact. |
| What did a character notice? | [Witness memories](RESIDENTS.md) respond to events in range in the same zone. Actors choose among eligible priorities and return to schedules. Walls, gaze and unspoken motives are outside this model. |
| What is available, and at what cost? | [Trade and crafting](EXCHANGE.md) support limited stock and funds, fixed prices, optional buyback, requirements, recipes and carry limits. The **T** key opens a trading partner’s station during dialogue. Gate the offer itself if a player must finish a conversation first. |
| How does a choice affect other groups? | [Group relations](DIPLOMACY.md) propagate standing through signed links and publish conflict, alliance, ceasefire or neutral flags. Authors decide how each flag changes the world. |
| Where do the character’s hands and feet go? | [Contact controls](IK.md) give Grove rigs ground placement and a reachable hand target. Imported skeletons and moving platforms need further work. |
| Where is a fact used? | [English retrieval](SEMANTIC.md) ranks related terms and records why they matched. Branch and date filters narrow the result. The writer can check the cited source before approving a repair. |

For a rhythm game, [Echo](DEADLINES.md) only needs two objects. For a rehearsal simulator, [Pia’s schedule](RESIDENTS.md) works with every RPG switch off. For a two-build campaign, [One Clear Night](EXCHANGE.md) has competing uses for an observatory. None of these scenarios or named characters is embedded in the game runtime.

## Verification

The editor’s logical search can buy, sell and craft, open a conversation, wait for the next deadline, and replay a path. It assumes instant travel within each zone and freezes routine movement. It cannot certify that a player will arrive in time. A separate keyboard driver tests whether the route is physically playable.

```sh
godot --headless --no-header --fixed-fps 60 --script tools/walkthrough.gd -- examples/prism_garden.brief.txt "Complete Bloom within 60 seconds"
godot --headless --no-header --fixed-fps 60 --script tests/garden_test.gd
godot --main-pack builds/Prism-Garden.pck
```

The first command plans and plays a route from the authored brief. The second loads the sample in the editor, changes a single rule, deliberately misses a deadline, recovers, restores a snapshot and reapplies the same action to check that the reward cannot double. The third opens the exported game for manual play.

All English commands run locally. For freer phrasing, the [four additional specialist roles](SPECIALISTS-5B.md) use the same validation and preview path. The regression suite checks each role with controlled replies and also tests one live local model request for each of the four roles. A green suite covers these cases. Unseen requests spanning many objects and revisions still need human review.
