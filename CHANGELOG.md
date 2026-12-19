# Changelog

## 1.1.11
- Reset now always resets. The button and `/gsplit reset` send the reset straight to the
  game, with no checks of GoldSplit's own. Before, GoldSplit decided for itself whether you
  were inside a dungeon, noticed a zone change a second and a half late, and a click in
  that gap was answered with "You are inside a dungeon" and did nothing.
- When the game itself refuses a reset you asked for, GoldSplit says so in chat.
- Leaving a dungeon no longer asks the game to stop sending the combat log. Forever blocks
  that request too and counted it as an addon error each time.

## 1.1.9
- GoldSplit no longer asks the game for the combat log when you enter a dungeon. Forever
  blocks that request and counted it as an addon error every time, which could lead to the
  game's "too many errors in your UI" warning.

## 1.1.8
- The instance count now follows the game: an instance holds its slot until one hour after
  you left it, not one hour after you entered. The timer on the Instances row shows when
  the next slot really frees.
- A reset the game carries out without its "has been reset" message is now counted. Before,
  the next run was taken for the same instance and left out of the count.
- When the game says "You have entered too many instances recently", GoldSplit takes its
  word for it, shows 5 of 5, and says when it expects the next slot.

## 1.1.7
- The minimap button is now made before login, so minimap addons that gather buttons into
  one panel pick it up. In 1.1.6 it was made a few seconds too late and stayed on the map.

## 1.1.6
- A minimap button. Left click hides or shows every window, right click opens setup, and
  you can drag it around the minimap. Minimap addons that gather buttons into one panel
  now pick GoldSplit up. Turn it off in setup or with `/gsplit minimap`.
- Each run now saves what it had earned at every boss kill. Nothing on screen changes; it
  is there so the saved file can show what each part of a route pays.

## 1.1.5
- The first button follows what you are doing: Start and Pause for the open-world
  stopwatch, Stop inside a tracked dungeon run (click twice), Start to track a run that was
  not being tracked.
- Reset now resets your instances with one click, like the game's own option. It only
  happens when you click it. `/gsplit reset` does the same. Right click on Reset clears the
  session counters, which is what the button used to do.

## 1.1.4
- Out of beta: first full release. No change to how the addon works.

## 1.1.3
- GoldSplit now draws all of its own buttons. The three button textures that came from
  MoneyLooter are gone, and with them the media folder and MoneyLooter's licence file.
- The close button is a plain X that lights up red. The session details button is a plus
  that turns into a minus.
- A thin gold line under every title bar, in the colour of the logo.

## 1.1.2
- One switch hides or shows every window at once: left click the addon button, type
  `/gsplit toggle`, or use the button at the top of the setup window. Each window keeps its
  own Show setting, so showing again brings back exactly the windows that were on.
- The addon button now has a tooltip. Right click still opens setup.

## 1.1.1
- The instance counter only counts new instances. Walking back into a dungeon that was not
  reset is the same instance and no longer counts, so "6 of 5" cannot happen.
- The warning at 5 instances is said once, when the limit is reached, not on every entry.
  The ping for a free slot only comes while you are outside a dungeon.
- Walking in and straight out again is no longer a run: no chat line, no run number, and it
  does not count as an attempt or a farm run.
- The run-out and reset split closes when a fresh instance starts, not on walking back in.
- If a reset was not seen by this account, a boss that is alive again marks the instance as
  new.

## 1.1.0
First version prepared for other players.
- Market prices fall back to Auctionator when TradeSkillMaster is not installed, with a
  one-time hint when neither is.
- Recording of gear, stats, professions, recipes, trainer lists and the detailed event log
  is now a setting, off by default, with a button to delete what was recorded.
- The raid checklist starts empty. `/gsplit raid clear` empties it.
- No item cooldown is tracked by default. `/gsplit track` and `/gsplit untrack` take an
  item link or an ID.
- Gold goal and checklist counts only include characters on the same realm.
- Skinning is recognised on any client language.
- A Data card in the setup window shows where prices come from.
- A welcome line on first install.

## 1.0.1
- Only the game's "has been reset" message counts as a reset. The reset command with nothing
  to reset no longer counts.
- The reset line in chat now shows the same instance count as the window.

## 1.0.0
- Splits window: times and deltas to a tenth of a second, steady timer, width that fits the
  boss names, its own scale, right-click menu, Preview, chime and pulsing banner on a new
  personal best, run gold row.
- The loop timer follows onto the character used to reset the dungeon.
- Setup window with five tabs, including Farms, gold goal and raid checklist.
- Warning at 5 instances an hour, and a ping when a slot frees up.
- Fixes: the splits window now updates with the main window hidden; one failed step at login
  no longer stops the windows being built; runs left open are counted; one chat line per
  boss kill and per run.

## 0.9.0 and earlier
- Dungeon run tracking, open-world stopwatch, loot list, farms, drop rates, gold goal, raid
  checklist, boss timers, speedrun routes and splits, run-out and reset timing, separate
  locks, setup page.
