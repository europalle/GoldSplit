# GoldSplit

Gold per hour and speedrun splits for dungeon farming in World of Warcraft: Forever.

GoldSplit times your dungeon runs, values what you loot, and tells you what each farm really
pays per hour on your own numbers. It also turns every run into a speedrun, with a splits
window in the style of a speedrun timer.

It only reads and records. It never buys, sells, moves, casts or clicks anything for you.

**Status: beta.** It has been used in the live game by one player so far. Expect rough edges,
and please report what you find.

## What it does

**Farm tracking**
- Times every dungeon run from zone-in to zone-out, and asks before it tracks a new dungeon.
- Values loot at market price (TradeSkillMaster or Auctionator) and never below vendor price.
- Shows gold, loot value, gold per hour, priciest drop and downtime in a small window.
- A loot list that docks to the left, right or bottom of the window.
- An open-world stopwatch for farms outside dungeons.
- A Farms tab that ranks every place you have farmed by net gold per hour, after repairs.
- Drop rates per farm, split into corpses looted and skins.

**Speedrun splits**
- Routes are found on their own from the bosses you kill. No boss lists to set up.
- A separate splits window with a big timer, deltas to a tenth of a second, gold splits,
  Previous Segment, Best Possible Time, Sum of Best and Personal Best.
- Compare against your personal best or your best segments.
- Choose which bosses count in the run.
- Optional: count run-out and reset time as an extra split, so the whole farm loop is timed.
  The timer follows you onto the character you reset with.
- A Preview button, so you can place the window in town.
- Right-click the splits window for a quick menu.

**Small helpers**
- Instances entered this hour, with a warning at 5 and a ping when a slot frees up.
- A gold goal with a time estimate at your current rate.
- A raid checklist you build yourself, counted across your characters' bags and banks.
- Reminders when an item you track comes off cooldown.

## Getting started

1. Install it and log in. The main window appears.
2. Walk into a dungeon. GoldSplit asks whether to track the run.
3. Kill a boss. The splits window starts a route.
4. `/gsplit setup`, or the gear button, opens the setup window with every setting.

## Commands

| Command | What it does |
|---|---|
| `/gsplit` | Status, and the last error if there was one |
| `/gsplit setup` | The setup window |
| `/gsplit toggle` | Hide or show every window at once (also a left click on the addon button) |
| `/gsplit show`, `hide` | The main window |
| `/gsplit lock`, `lock splits` | Lock the main window or the splits window |
| `/gsplit splits` | Show or hide the splits window |
| `/gsplit speedrun` | Speedrun view on or off |
| `/gsplit compare` | Personal best or best segments |
| `/gsplit preview` | Show the splits window with one of your runs |
| `/gsplit routes` | Your routes and best splits |
| `/gsplit farms` | Every place farmed, with your gold per hour |
| `/gsplit drops <farm>` | Drop rates |
| `/gsplit runs`, `best` | Recent runs and best times |
| `/gsplit raid` | Raid checklist: `add`, `remove`, `clear` |
| `/gsplit goal <gold> <name>` | Set a gold goal |
| `/gsplit track <item>`, `untrack <item>` | Cooldown reminders |

## Requirements

- World of Warcraft: Forever (interface 16001).
- Optional, for market prices: TradeSkillMaster or Auctionator. Without either, loot is
  valued at vendor price and gold per hour will read low.

## What it saves

Everything is stored in the game's own saved-variables file on your computer. Nothing leaves
your machine: addons cannot reach the internet.

By default GoldSplit saves your runs, farms, best times, settings, bag and bank item counts
(for the raid checklist) and your gold (for the gold goal).

There is an optional setting, off by default, that also records gear, stats, professions,
recipes, trainer lists and a detailed event log for use by outside tools. You can delete what
it recorded from the setup window at any time.

## Known limits

- English text only. Loot, reset and skinning detection are built to work on other client
  languages, but have not been tested there yet.
- Kills are not counted inside dungeons, because the game does not let addons read the combat
  log there. Corpses looted are shown instead.
- Only your own loot and your own share of coin are counted in a group.
- A reset is noticed when a character on your account sees the game's "has been reset"
  message with GoldSplit loaded.
- The instance counter assumes the limit of 5 an hour.

## Made with AI

GoldSplit was built with AI. The code was written by Claude, an AI model made by Anthropic,
working to the author's direction. The author decided what it should do, played with every
version in the game and reported what broke.

## No donations

GoldSplit is free and does not take donations.

## Credits and licence

GoldSplit is released under the MIT licence. See LICENSE.txt. It ships no code or images
from any other addon.

Thanks to MoneyLooter by Will0w7, whose compact farm window inspired the layout of the main
window.
