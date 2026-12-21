WELCOME = true          -- this suite wants the first-time setup to open by itself
dofile("t100_common.lua")
function ResetInstances() end
HOOKS = {}; function hooksecurefunc(name, fn) HOOKS[name] = fn end
load_addon()
local function wiz() return frame("GoldSplitWelcomeFrame") end
local function btn(text) local hit; for _, fr in ipairs(FRAMES) do if fr.plain == text then hit = fr end end; return hit end
local function click(text) local b = btn(text); assert(b, "no control called " .. text); b.scripts.OnClick(b, "LeftButton") end
local function tick(text, on) local b = btn(text); assert(b, "no tick box called " .. text); b.checked = on; b.scripts.OnClick(b) end
local function main() local t = {}; for _, fs in ipairs(frame("GoldSplitFrame").fs) do t[#t + 1] = strip(fs.text) end; return table.concat(t, "|") end
local function splits() local t = {}; local f = frame("GoldSplitSplitsFrame"); for _, fs in ipairs(f and f.fs or {}) do t[#t + 1] = strip(fs.text) end; return table.concat(t, "|") end
local function wizText() local t = {}; for _, fr in ipairs(FRAMES) do if fr.shown ~= false then for _, fs in ipairs(fr.fs or {}) do t[#t + 1] = strip(fs.text) end end end; return table.concat(t, "|") end
local opt = GoldSplitDB.opt

-- 1. a new install: it opens by itself, and both windows show a sample
check(wiz() and wiz().shown and wiz().page == 1, "the setup window opens by itself on a new install", wiz() and tostring(wiz().shown))
check(GoldSplitDB.welcome == nil, "nothing is flagged just because it opened")
check(main():find("Second Boss:") and main():find("GPH:|"), "the gold window shows a sample run while setup is open", main():sub(1, 200))
check(btn("Start setup  -  about a minute") and btn("I am already set up") and btn("Don't show this again"), "the first screen has Start and the two ways out")

-- 2. the X only puts it off
wiz().Close.scripts.OnClick(wiz().Close); advance(2)
check(not wiz().shown and GoldSplitDB.welcome == nil, "closing with the X flags nothing")
check(not main():find("Second Boss:"), "and the sample is gone with the window", main():sub(1, 120))
relog(PNAME, PSUR, PCLASS)
check(wiz().shown, "so it is back at the next login")

-- 3. the whole flow
click("Start setup  -  about a minute")
check(wiz().page == 2 and wizText():find("What do you want to see?"), "Start goes to the first question")
click("Gold overview")
check(opt.shown == true and opt.splitsShown == false and btn("Gold overview").on, "Gold overview: only the gold window", tostring(opt.splitsShown))
click("Speedrun splits")
check(opt.shown == false and opt.splitsShown == true and opt.speedrun == true, "Speedrun splits: only the split timer, in its speedrun look")
check(frame("GoldSplitFrame").shown == false and splits():find("Preview") ~= nil or splits() ~= "", "the windows follow at once")
click("Both")
check(opt.shown == true and opt.splitsShown == true and frame("GoldSplitFrame").shown, "Both: both windows")
click("Next")
check(wiz().page == 3 and wizText():find("Where does your loot come from?"), "Next goes to the loot question")
click("It comes by mail")
check(opt.lootFrom == "mail" and main():find("GPH:||TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew", 1, true), "by mail: the sample's gold per hour carries the warning sign", main():sub(1, 300))
click("I loot the mobs")
check(opt.lootFrom == nil and not main():find("AlertNew"), "from the mobs: no sign")
click("It comes by mail")
click("Next")
check(wiz().page == 4 and wizText():find("Which rows do you want?"), "then the rows")
check(main():find("Priciest:|") and not main():find("TGPH:|"), "as it comes: Priciest on, TGPH off")
tick("Priciest drop", false)
check(opt.rows.priciest == false and not main():find("Priciest:|"), "unticking a row takes it out of the gold window at once")
tick("TGPH", true)
check(opt.rows.tgph == true and main():find("TGPH:|"), "ticking TGPH puts it in")
check(splits():find("Sum of Best"), "the split timer shows Sum of Best", splits():sub(1, 300))
tick("Sum of Best", false)
check(opt.srInfo.sob == false and not splits():find("Sum of Best") and splits():find("Personal Best"), "unticking Sum of Best removes that row and keeps the others", splits():sub(1, 400))
click("Back"); check(wiz().page == 3, "Back goes back")
click("Next"); click("Next")
check(wiz().page == 5 and wizText():find("Sell your dungeon loot at a vendor?") and wizText():find("Step 4 of 4"), "then the selling question", wizText():sub(1, 300))
check(opt.sell == nil and btn("Yes, offer it").on and not btn("No, I sell it myself").on, "selling starts on: offered, nothing stored")
check(btn("Blue").on and btn("Grey").on and not btn("Purple").on, "and on blue: everything up to blue is lit")
click("No, I sell it myself")
check(opt.sell == false and btn("No, I sell it myself").on and not btn("Yes, offer it").on, "No switches the offer off")
click("Yes, offer it")
check(opt.sell == nil, "Yes switches it back on")
click("Green")
check(opt.sellMax == 2 and btn("Green").on and not btn("Blue").on, "Green: up to green, blue no longer lit", tostring(opt.sellMax))
tick("Keep what the auction house pays more for", false)
check(opt.sellKeepAH == false, "the auction house tick box can be switched off")
tick("Keep what the auction house pays more for", true)
click("Next")
local w5 = wizText()
check(wiz().page == 6 and w5:find("You are set") and w5:find("Gold window and split timer") and w5:find("By mail, counted when you collect it") and w5:find("9 in the gold window, 4 under the timer") and w5:find("Asks at a vendor, up to green items"), "the last screen sums up what was chosen", w5:sub(1, 700))
opt.sellMax = nil
CHAT = {}
click("Finish")
check(GoldSplitDB.welcome == "done" and not wiz().shown and chatHas("Setup finished"), "Finish flags it complete and says how to get back")
advance(2)
check(not main():find("Second Boss:"), "the sample ends with it")
relog(PNAME, PSUR, PCLASS)
check(not (wiz() and wiz().shown), "once finished it does not open by itself")
slash("setup")
check(wiz().shown and wiz().page == 1, "/gsplit setup opens it again")

-- 4. the two ways out on the first screen
click("Don't show this again")
check(GoldSplitDB.welcome == "never" and not wiz().shown, "Don't show this again flags it")
relog(PNAME, PSUR, PCLASS); check(not (wiz() and wiz().shown), "and it stays away")
GoldSplitDB.welcome = nil; relog(PNAME, PSUR, PCLASS)
click("I am already set up")
check(GoldSplitDB.welcome == "done" and not wiz().shown, "I am already set up marks it complete")

-- 5. clicking through changes nothing you had set
opt = GoldSplitDB.opt
opt.splitsShown, opt.hideAll, opt.speedrun = false, true, false
local rowsBefore = opt.rows.priciest
slash("setup")
check(frame("GoldSplitFrame").shown, "with everything hidden the gold window still shows its sample while setup is open")
click("Start setup  -  about a minute"); click("Next"); click("Next"); click("Next"); click("Next"); click("Finish"); advance(2)
check(opt.splitsShown == false and opt.hideAll == true and opt.speedrun == false and opt.rows.priciest == rowsBefore and opt.sell == nil and opt.sellMax == nil, "Start, four times Next, Finish leaves every setting as it was")
check(frame("GoldSplitFrame").shown == false, "and what was hidden is hidden again")
opt.hideAll = nil

-- 6. never in a dungeon or a fight: it waits
GoldSplitDB.welcome = nil
INSIDE = true
relog(PNAME, PSUR, PCLASS)
check(not (wiz() and wiz().shown), "logging in inside a dungeon: not opened")
INSIDE = false; fire("PLAYER_ENTERING_WORLD"); advance(3); advance(30)
check(wiz().shown, "it opens once you are out")
click("Don't show this again")

-- 7. the tabbed window is "settings" and has its own command
slash("options")
local set = frame("GoldSplitSetupFrame")
local titles = {}; for _, fr in ipairs(FRAMES) do for _, fs in ipairs(fr.fs or {}) do if strip(fs.text) == "GoldSplit settings" then titles[#titles + 1] = 1 end end end
check(set and set.shown and #titles >= 1, "/gsplit options opens the settings window")
check(GoldSplitDB.lastError == nil, "no internal error", GoldSplitDB.lastError and (tostring(GoldSplitDB.lastError.where) .. ": " .. tostring(GoldSplitDB.lastError.err)))
done("1.2.3 first-time setup")
