dofile("t100_common.lua")
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
local opt = GoldSplitDB.opt
slash("speedrun on")
enter(); advance(60); kill("A", 1); advance(2)
local main, sp, loot = frame("GoldSplitFrame"), frame("GoldSplitSplitsFrame"), frame("GoldSplitLootFrame")
check(main.shown and sp.shown, "both windows up during a run")
-- the addon button: everything off, also mid-run, and it stays off on the next refresh
GoldSplit_OnAddonCompartmentClick("GoldSplit", "LeftButton")
check(main.shown == false and sp.shown == false, "addon button hides the main and the splits window")
advance(3); kill("B", 2); advance(3)
check(main.shown == false and sp.shown == false, "they stay hidden while the run goes on")
check(#me().runs[1].bosses == 2, "tracking carries on while hidden")
check(opt.shown ~= false and opt.splitsShown ~= false, "each window's own setting is untouched")
check(chatHas("All windows hidden"), "says so once")
-- and back
GoldSplit_OnAddonCompartmentClick("GoldSplit", "LeftButton")
check(main.shown and sp.shown, "addon button shows them again")
-- a window that was off stays off when everything comes back
opt.splitsShown = false
slash("toggle"); slash("toggle"); advance(1)
check(main.shown and sp.shown == false, "/gsplit toggle brings back only the windows that were on")
opt.splitsShown = true; advance(1)
-- asking for one window by name brings the windows back
slash("toggle"); check(main.shown == false, "hidden again")
slash("show"); advance(1)
check(main.shown and sp.shown and opt.hideAll == nil, "/gsplit show ends hide-all")
slash("toggle"); slash("preview")
check(opt.hideAll == nil, "preview ends hide-all")
slash("preview")
-- setup: the button on every tab, and ticking Show
slash("options")
local allBtn; for _, fr in ipairs(FRAMES) do if fr.Label and strip(fr.Label.text) == "Hide all windows" then allBtn = fr end end
check(allBtn ~= nil, "setup has a hide-all button")
allBtn.scripts.OnClick(allBtn, "LeftButton")
check(main.shown == false and sp.shown == false and strip(allBtn.Label.text) == "Show all windows", "setup button hides everything and relabels", strip(allBtn.Label.text))
check(frame("GoldSplitSetupFrame").shown, "the setup window itself stays open")
local shows = {}
for _, fr in ipairs(FRAMES) do if fr.fs and fr.fs[1] and strip(fr.fs[1].text) == "Show" and fr.scripts.OnClick then shows[#shows + 1] = fr end end
shows[1].checked = true; shows[1].scripts.OnClick(shows[1])
check(main.shown and opt.hideAll == nil, "ticking a window's Show brings the windows back")
-- tooltip on the addon button, and right click
TIPS = {}
GoldSplit_OnAddonCompartmentEnter("GoldSplit", {}); GoldSplit_OnAddonCompartmentLeave("GoldSplit", {})
check(TIPS[1] == "GoldSplit", "addon button tooltip")
frame("GoldSplitSetupFrame"):Hide()
GoldSplit_OnAddonCompartmentClick("GoldSplit", "RightButton")
check(frame("GoldSplitSetupFrame").shown, "right click opens setup")
leave()
done("1.1.2 hide all")
