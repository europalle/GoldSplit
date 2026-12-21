# GoldSplit

![Status: release](https://img.shields.io/badge/STATUS-RELEASE-3fb950?style=for-the-badge&labelColor=3a3a3a) ![Built with AI](https://img.shields.io/badge/BUILT%20WITH-AI-2f81f7?style=for-the-badge&labelColor=3a3a3a) ![License: MIT](https://img.shields.io/badge/LICENSE-MIT-3fb950?style=for-the-badge&labelColor=3a3a3a)

GoldSplit is for players who farm dungeons for gold and want to know what it really pays:

*   Gold per hour for every run, with loot valued at market price
*   A speedrun timer with boss splits, personal bests and gold splits
*   Your farms ranked by what they actually earned you, after repairs
*   Routes found on their own from the bosses you kill, with nothing to set up
*   A warning at 5 instances an hour, and a ping when a slot frees up
*   Your dungeon loot sold at a vendor in one click, after it asks
*   Never plays for you: it reads and records. Two things happen on your click and never otherwise: Reset resets your instances, Sell sells your dungeon loot

## Speedrun your farm

Kill a boss and GoldSplit starts a route. From then on every run is timed against your personal best, boss by boss, to a tenth of a second. Beat a segment and it turns gold. Beat the run and you get a chime and a NEW PB.

Compare against your best run or your best segments, choose which bosses count, and optionally time the run out and the reset too, so the whole farm loop is on the clock.

## Know what a farm pays

The Farms tab lists every place you have farmed, best first: net gold per hour, time spent, runs, deaths and repair bills. Click a farm for its drop rates. No more guessing whether that dungeon is worth it.

## Sell the loot in one click

GoldSplit already knows what you picked up in your runs. Open a vendor and it lists that loot with what it sells for, and asks: Sell, or Not now. Nothing is sold without your click.

You decide what it may sell: items up to grey, white, green, blue or purple, and whether to keep what the auction house pays more for. Potions, food and arrows are never offered, nor anything you did not loot in a tracked run. Click an item in the list to keep it, now and next time. Switch the whole thing off in the Selling tab of the settings.

## Getting started

The first time you log in, a short setup asks four things: what you want to see, where your loot comes from, which rows to show, and whether to offer your loot at a vendor. Your windows show a sample while you answer. After that, walk into a dungeon and GoldSplit asks whether to track the run. `/gsplit setup` runs the setup again; `/gsplit options`, or the gear button, opens the settings with every option and command.

## Prices

Loot is valued with TradeSkillMaster or Auctionator, whichever you have, and never below vendor price. With neither installed it falls back to vendor prices and gold per hour will read low.

## Did you know?

Right-click the splits window for a quick menu. Left-click the addon button near the minimap to hide or show every GoldSplit window at once. The Preview button in setup lets you place the splits window while standing in town.

## Made with AI

GoldSplit was built with AI. The code was written by Claude, an AI model made by Anthropic, working to my direction. I decided what it should do, played with every version in the game and reported what broke. I tested and debugged it in game, but the base code was generated with AI. If that matters to you either way, now you know. Don't wanna use it? That's alright. I do :)

## No donations

GoldSplit is free and does not take donations. If it helps you, tell a guildmate.

## Found a bug?

Open an issue on this repository, or leave a comment on the [CurseForge page](https://www.curseforge.com/wow/addons/goldsplit). Say what you were doing and what `/gsplit` prints. It shows the last error.

## Good to know

*   Made for World of Warcraft: Forever.
*   GoldSplit is new. It has been used in the live game by one player so far, so please report what you find.
*   English text only. Detection of loot, resets and skinning is built to work on other client languages but has not been tested there.
*   Kills are not counted inside dungeons, because the game does not let addons read the combat log there. Corpses looted are shown instead.
*   Everything is saved in the game's own saved-variables file on your computer. Nothing leaves your machine.

## Commands

| Command | What it does |
|---|---|
| `/gsplit` | Status, and the last error if there was one |
| `/gsplit setup` | The first-time setup: what to show, your loot, the rows |
| `/gsplit options` | The settings window |
| `/gsplit sell` | At a vendor: offer to sell your dungeon loot |
| `/gsplit reset` | Reset your instances (also the Reset button) |
| `/gsplit toggle` | Hide or show every window at once (also a left click on the addon button) |
| `/gsplit minimap` | Turn the minimap button off or on |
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

## What it saves

Everything is stored in the game's own saved-variables file on your computer. Nothing leaves
your machine: addons cannot reach the internet.

By default GoldSplit saves your runs, farms, best times, settings, bag and bank item counts
(for the raid checklist) and your gold (for the gold goal).

There is an optional setting, off by default, that also records gear, stats, professions,
recipes, trainer lists and a detailed event log for use by outside tools. You can delete what
it recorded from the settings window at any time.

## Tests

The `tests` folder holds a mock WoW client and the test suites. See `tests/README.md`.

## Licence

MIT. GoldSplit ships no code or images from any other addon. Thanks to MoneyLooter by Will0w7, whose compact farm window inspired the layout of the main window.
