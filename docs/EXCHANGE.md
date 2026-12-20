# Trade and crafting

Use a project edit to give an actor or an ordinary prop a store, recipes or both. Items, currency and station names belong to the project. A fresh world has no market, currency, inventory limits or mandatory RPG systems. Enable inventory for the interaction menu. Disable it to hide the stations while preserving the saved stock. Carry limits continue to apply to all item grants.

## Try two routes

Paste these lines together into a blank project's English editor. The test suite runs this same example.

```text
Name the game "One Clear Night"
Start in Main at (0, 7)
Enable inventory, journal and progression
Disable combat
Set the build budget to 2 points
Add a build named Maker with 2 repair
Add a build named Host with 2 speech
Set each level to 50 XP
At level 2 give Maker a perk named Precision for 1 repair
At level 2 give Host a perk named Presence for 1 speech
Add a faction named Observatory
Add a faction named School
Enable faction simulation
Share reputation from Observatory to School by -50%
Share reputation from School to Observatory by -50%
Add a key named Coin
Add a key named Glass
Add a key named Frame
Add a key named Lens
Add a pickup named Purse at (0, 4) for 8 Coin
Add an actor named Ada at (-3, 2)
Add a console named Bench at (3, 2)
Add an actor named Jo at (0, -2)
Use Coin as currency
Set the inventory cap of Lens to 1
Stock Ada with 2 Glass at 2 Coin each
Stock Ada with 1 Frame at 3 Coin each
Let Ada buy Glass for 1 Coin
Give Ada a till of 4 Coin
At Bench craft 1 Lens from 2 Glass and 1 Frame
Require have 1 Frame to craft Lens at Bench
Add a quest named Focus
Add stage polish to Focus: "Buy two Glass and one Frame from Ada. Make a Lens at the Bench and bring it to Jo."
Add final stage research to Focus: "You aligned the telescope in time to record the eclipse."
Add final stage class to Focus: "You opened the dome to the school for a midnight lesson."
Add dialogue night for Jo: "One telescope, two requests. How should we use tonight?"
Add choice "I'll prepare the instrument." to night if Focus is none then set Focus to polish and give 50 xp
Add choice "Calibrate it for research." to night if Focus is polish and have 1 Lens and repair >= 4 then take 1 Lens and set Focus to research and give 4 rep with Observatory
Add choice "Host a lesson." to night if Focus is polish and have 1 Lens and speech >= 4 then take 1 Lens and set Focus to class and give 4 rep with School
Add choice "Later." to night
```

Choose Maker or Host and collect the Purse. Ask Jo to start Focus. This grants 50 XP, raises you to level two and unlocks a perk that brings your chosen specialty to four. Buy two Glass and one Frame from Ada, then use the Bench to craft the Lens. Return to Jo. Maker can calibrate the telescope. Host can teach a class. Each route spends the same seven coins and awards four reputation with one group while its rival loses two. Save after a purchase to test that loading preserves the exact stock and funds.

## Edit individual rules

Each line below is an independent example for that project.

```text
Set the inventory limit for Coin to 100
Remove the inventory cap of Lens
Stock Ada with 5 Glass at 4 Coin each
Require speech >= 2 and rep with School >= 2 to buy Glass at Ada
Require nothing to trade Glass at Ada
Require repair >= 2 to craft Lens at Bench
Remove the buyback for Glass at Ada
Remove the offer for Frame at Ada
Remove the recipe for Lens at Bench
Clear exchange
```

Stocking an item updates its starting quantity and price while preserving any buyback and conditions. Restating a recipe replaces its output count and ingredients while keeping its gate. Use a stable reference such as `actors.ada` if names collide. A requirement on a trade gates both directions. Existing quest stages, flags, item counts, effective skills and faction standing are evaluated again when the player confirms. Ingredient checks run separately and only the listed ingredients are consumed.

## Accounting and saves

- Purchases transfer one item per click. Buyback is optional, must be positive and cannot exceed the posted price. A buyback returns the item to stock. A till starts at zero unless funded and grows with purchases. Set stock to zero to start with an empty shelf.
- Recipes work without currency. Each one consumes positive quantities and produces one item type per batch. Direct self-inputs are rejected. Authors can still design profitable routes across stores or multi-step crafting cycles. Check those ratios during balancing.
- Carry limits count each item separately. Capacity, funds, stock, ingredients and access are checked before any item or balance changes. Giving up the last equipped copy clears its equipment slot. Active dialogue blocks transactions. The controller checks interaction distance and the runtime checks the current zone, including moving actors.
- The optional project field `exchange` holds the rules. Save data in `markets` tracks stock and till by station. Price, recipe and gate changes may be approved under the usual migration checks if the saved market layout remains compatible. Changing the starting stock or funds, renaming a stocked item or station ID, removing a buyback, tightening a carry limit or changing currency requires a fresh run.

Run `godot --headless --script tests/exchange_test.gd` from the project directory.
