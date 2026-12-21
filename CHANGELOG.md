# Changelog

## 1.3.0
- **Sell your dungeon loot in one click.** GoldSplit already knows what you picked up in your
  tracked runs. Open a vendor and it lists that loot with what it sells for, and asks: Sell,
  or Not now. Nothing is ever sold without your click on Sell. It is on by default and can be
  switched off in the new Selling tab of the settings, or in the setup.
- You decide what it may sell: items up to grey, white, green, blue or purple (blue to begin
  with), and whether to keep what the auction house pays more for (kept to begin with). With
  no price addon installed, green and better items that can be traded are kept too.
- Never offered: potions, food and arrows, anything you did not loot in a tracked run, a
  stack that holds more than your runs gave you, and items with no vendor price.
- Click an item in the sell window to keep it, now and next time. Click it again to sell it.
- Loot collected from Lost Item mail counts as dungeon loot here too.
- `/gsplit sell` opens the offer at a vendor, also when the automatic offer is off.
- **The instance count is exact again.** Versions 1.2.0 to 1.2.4 read an "instance id" from
  the mobs in a dungeon. On Forever that number is different for every mob, so every run was
  flagged and the count stayed marked with "~". GoldSplit no longer reads it. The count now
  follows the game's own "has been reset" line: a visit after that line is a new instance,
  and walking back in alone with no reset is the same one. Then the count is exact, the
  reset line in chat carries it and the warning at 5 an hour is said as you walk in. When
  something had to be worked out (a reset the game did not confirm, a long break, a group)
  the count is still shown, with a "~", and stays out of chat.
- The first-time setup has a fourth question for this. If you already finished the setup it
  does not open again: the offer simply appears at your next vendor visit.

## 1.2.4
- The same addon as 1.2.3, released again under a plain version number. 1.2.3 went out
  as a beta file and was not picked up as an update. Nothing in the addon changed.

## 1.2.3
- **A first-time setup.** A window of its own asks three things: what you want to see (the
  gold window, the split timer, or both), where your loot comes from, and which rows to
  show. While it is open both windows show a sample, so every choice is visible at once. It
  opens when you log in until you finish it, press "I am already set up" or "Don't show
  this again"; closing it with the X only puts it off. `/gsplit setup` opens it any time.
  Each step starts on what you have now, so clicking through changes nothing.
- The tabbed window is now called settings: the gear button or `/gsplit options` opens it.
- **Loot by mail as a choice.** With it on, gold per hour is your average for the dungeon:
  everything collected so far over all the time spent there.
- The rows under the speedrun timer (Previous Segment, Best Possible Time, Sum of Best,
  Personal Best) can each be switched off.
- **Loot that comes by mail is counted.** A boss you kill and do not loot has its loot mailed
  to you by Steamwheedle Lost and Found ("Lost Item"). GoldSplit counts those items when they
  leave your mailbox, whoever takes them out: the game's mail window, TradeSkillMaster or any
  other addon. They go to the farm's totals and, if it is still open, to the session, never
  to a run's splits. The mail does not say where it is from, so it is credited to the farm
  whose bosses were left unlooted, else to the last farm. English game client only for now.
- **A warning sign on gold per hour while loot is waiting.** When bosses die and are not
  looted, GPH and TGPH show a small yellow warning sign. Hover it: it says how many bosses
  were left and that the number is right again once you collect the mail.
- Items handed over at a mailbox, the auction house or in a trade are no longer taken for
  loot by the open-world stopwatch.
- Looted coin is counted again after a mailbox visit. On Forever the game does not always say
  the mailbox was closed, and until the next /reload GoldSplit filed every coin you looted as
  mail and left it out of the run, the session and gold per hour. A window is now also taken
  as closed when a fight starts, after a loading screen, and when the game reports the
  interaction as ended.
- New optional row: **TGPH**, gold per hour after the consumables you used. Potions,
  elixirs, food, bandages, arrows and bullets that leave your bags during a farm are
  counted at the same price as loot, so a potion you loot and drink comes to zero. Items
  you sell, mail, bank, auction or trade away are not counted. Switch it on in the
  first-time setup, or in settings under "Rows in the main window". With "Session details" on there is a "Consumes used" row too.
- Instances are now told apart by their own id. The game gives every copy of a dungeon an
  id, and it is part of the GUID of each creature inside. GoldSplit reads it from a mob you
  target, mouse over, see a nameplate of or loot. The same id is the same instance even if
  a reset was thought to have happened; a new id is a new instance even if no reset was
  seen.
- The instance count is only stated in chat when it is exact, meaning every entry in the
  last hour has an id. Until then the window shows the count with a "~" in front, and the
  "Instance 5 of 5", "slot is free again" and reset lines leave the number out.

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
