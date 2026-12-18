dofile("t100_common.lua")
-- an older version's data is on disk: the update line should appear once
GoldSplitDB = { version = "0.9.0" }
-- stray-global and undefined-global watch
WRITES, MISSING = {}, {}
local known = { GetTime=1, InCombatLockdown=1, C_SpecializationInfo=1, GetTalentTabInfo=1, UnitExists=1, UnitCreatureFamily=1, GetSubZoneText=1,
  GetRepairAllCost=1, C_Spell=1, GetSpellInfo=1, InterfaceOptions_AddCategory=1, InterfaceOptionsFrame_OpenToCategory=1, hooksecurefunc=1,
  ResetInstances=1, IsMouseButtonDown=1, GameFontHighlight=1, CR_HIT_MELEE=1, CR_HIT_RANGED=1, Constants=1, GetRangedHaste=1,
  GetRangedHitModifier=1, GoldSplitDB=1, SOUNDKIT=1, Auctionator=1, GetCombatRatingBonus=1, GetItemInfo=1, GetItemCount=1, GetItemCooldown=1, GetItemIcon=1,
  GetNumSkillLines=1, GetSkillLineInfo=1, GetContainerNumSlots=1, GetContainerItemInfo=1, GetNumTradeSkills=1, GetTradeSkillInfo=1,
  GetTradeSkillLine=1, GetTradeSkillItemLink=1, GetTradeSkillNumReagents=1, GetTradeSkillReagentInfo=1, GetTradeSkillReagentItemLink=1 }
local chunk = assert(loadfile("../GoldSplit.lua"))
setfenv(chunk, setmetatable({}, { __index = function(_, k) local v = _G[k]; if v == nil and not known[k] then MISSING[k] = true end return v end,
  __newindex = function(_, k, v) WRITES[tostring(k)] = true; rawset(_G, k, v) end }))
-- one login step fails on purpose: the windows must still be built
local realLink = GetInventoryItemLink
GetInventoryItemLink = function() error("boom") end
chunk("GoldSplit"); fire("PLAYER_LOGIN"); advance(5); advance(5)
GetInventoryItemLink = realLink
check(frame("GoldSplitFrame") ~= nil, "main window built although a login step failed")
check(GoldSplitDB.lastError and GoldSplitDB.lastError.where == "login step 1", "the failed step is recorded", GoldSplitDB.lastError and GoldSplitDB.lastError.where)
GoldSplitDB.lastError = nil
check(chatHas("Updated to v1%.1%."), "one-time update line")
local opt = GoldSplitDB.opt
GoldSplitDB.autoTrack.Maraudon = true

-- player casts only
local unitOnly = false
for _, fr in ipairs(FRAMES) do if fr.unitEvents and fr.unitEvents.UNIT_SPELLCAST_SUCCEEDED == "player" then unitOnly = true end end
check(unitOnly, "spell casts registered for the player only")

-- some farm data
slash("speedrun on")
for n = 1, 3 do
  enter(); advance(100 - n * 5); kill("A", 1); advance(200 - n * 5); kill("B", 2)
  fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:7067::::|h[Elemental Earth]|h|rx2.")
  MONEY = MONEY + 2500; fire("PLAYER_MONEY")
  advance(10); leave(); advance(20)
end

-- combat log: readable events still count kills
INSIDE = true; fire("PLAYER_ENTERING_WORLD"); advance(3)
CLEU = { 0, "UNIT_DIED", nil, nil, nil, nil, nil, "Creature-0-1-2-3-999-000", "Some Mob" }
fire("COMBAT_LOG_EVENT_UNFILTERED")
check(me().runs[#me().runs].kills == 1, "readable combat log still counts kills")
leave()
-- unreadable: switches itself off after 300 events
relog("Bubbi", "Hunter", "HUNTER")
GoldSplitDB.autoTrack.Maraudon = true
enter()
local cl; for _, fr in ipairs(FRAMES) do if fr.events.COMBAT_LOG_EVENT_UNFILTERED then cl = fr end end
check(cl ~= nil, "combat log listener on inside a dungeon")
CLEU = {}
for i = 1, 299 do fire("COMBAT_LOG_EVENT_UNFILTERED") end
check(cl.events.COMBAT_LOG_EVENT_UNFILTERED == true, "still listening at 299 unreadable events")
fire("COMBAT_LOG_EVENT_UNFILTERED")
check(cl.events.COMBAT_LOG_EVENT_UNFILTERED == nil, "listener switched off after 300 unreadable events")
-- a combat log read that throws must not escape
CombatLogGetCurrentEventInfo = function() error("secret") end
check(pcall(cl.scripts.OnEvent, cl), "a failing combat log read is contained")
leave(); enter()
check(cl.events.COMBAT_LOG_EVENT_UNFILTERED == nil, "and it stays off for the session")
leave()
opt = GoldSplitDB.opt

-- setup window
slash("setup")
local setup, content = frame("GoldSplitSetupFrame"), frame("GoldSplitSetupContent")
check(setup and setup.shown and content and content.parent == setup, "setup window open with the page inside")
local tabs = {}
for _, fr in ipairs(FRAMES) do if fr.Under then tabs[#tabs + 1] = fr end end
local names = {}
for _, t in ipairs(tabs) do names[#names + 1] = strip(t.Label.text) end
check(table.concat(names, ",") == "Windows,Speedrun,Tracking,Farms,Help", "five tabs", table.concat(names, ","))
check(GoldSplitDB.lastError == nil, "every tab built", GoldSplitDB.lastError and GoldSplitDB.lastError.err)

-- Farms tab
tabs[4].scripts.OnClick(tabs[4], "LeftButton")
local farmRows = {}
for _, fr in ipairs(FRAMES) do if fr.cells then farmRows[#farmRows + 1] = fr end end
check(#farmRows == 12, "twelve farm rows", #farmRows)
check(farmRows[1].shown and farmRows[1].key == "Maraudon", "Maraudon listed", farmRows[1].key)
check(strip(farmRows[1].cells[1].text) ~= "" and strip(farmRows[1].cells[3].text) == "4", "rate and run count filled", strip(farmRows[1].cells[1].text) .. " / " .. strip(farmRows[1].cells[3].text))
check(farmRows[2].shown == false, "unused farm rows hidden")
local n0 = #CHAT
farmRows[1].scripts.OnClick(farmRows[1], "LeftButton")
check(chatHas("corpses looted", n0), "clicking a farm prints its drops", CHAT[#CHAT])

-- Tracking tab: gold goal through the box
tabs[3].scripts.OnClick(tabs[3], "LeftButton")
local box; for _, fr in ipairs(FRAMES) do if fr.kind == "EditBox" then box = fr end end
check(box ~= nil, "goal box exists")
box.text = "400"; box.scripts.OnEnterPressed(box)
check(GoldSplitDB.goal and GoldSplitDB.goal.amount == 4000000, "goal set from the box", GoldSplitDB.goal and GoldSplitDB.goal.amount)
slash("goal 250 Dawn Armor")
box.text = "300"; box.scripts.OnEnterPressed(box)
check(GoldSplitDB.goal.amount == 3000000 and GoldSplitDB.goal.name == "Dawn Armor", "goal name kept when the amount changes", GoldSplitDB.goal.name)

-- Speedrun tab: forget takes two clicks; untick a boss rebuilds the route
tabs[2].scripts.OnClick(tabs[2], "LeftButton")
local forget; for _, fr in ipairs(FRAMES) do if fr.Label and strip(fr.Label.text) == "Forget this dungeon's best times" then forget = fr end end
check(forget ~= nil, "forget button found")
local routesBefore = me().records.Maraudon.routes["A > B"]
forget.scripts.OnClick(forget, "LeftButton")
check(me().records.Maraudon.routes["A > B"] == routesBefore and strip(forget.Label.text):find("Click again"), "first click only arms it", strip(forget.Label.text))
local bossA; for _, fr in ipairs(FRAMES) do if fr.boss == "A" then bossA = fr end end
check(bossA ~= nil, "boss tick box for A")
bossA.checked = false; bossA.scripts.OnClick(bossA)
check(me().records.Maraudon.routes["B"] ~= nil and me().records.Maraudon.routes["A > B"] == nil, "unticking a boss rebuilds the routes")
check(strip(forget.Label.text) == "Forget this dungeon's best times", "forget disarmed by doing something else")
bossA.checked = true; bossA.scripts.OnClick(bossA)
forget.scripts.OnClick(forget, "LeftButton"); forget.scripts.OnClick(forget, "LeftButton")
check(next(me().records.Maraudon.routes) == nil, "second click forgets the best times")

-- click everything, twice, on every tab
for pass = 1, 2 do
  for i = 1, 5 do
    tabs[i].scripts.OnClick(tabs[i], "LeftButton")
    for _, fr in ipairs(FRAMES) do
      local label = (fr.Label and strip(fr.Label.text)) or (fr.fs and fr.fs[1] and strip(fr.fs[1].text)) or ""
      if fr.scripts.OnClick and not fr.Under and not fr.Foot2 and fr.frameName ~= "GoldSplitMenu" and not label:find("Hide") and not label:find("all windows") and label ~= "Show" then
        fr.checked = not fr.checked
        local ok, err = pcall(fr.scripts.OnClick, fr, "LeftButton")
        check(ok, "click: " .. label, err)
      end
      if fr.scripts.OnValueChanged and fr.value then
        local ok, err = pcall(fr.scripts.OnValueChanged, fr, fr.value)
        check(ok, "slider", err)
      end
    end
    advance(2)
  end
end
check(GoldSplitDB.lastError == nil, "no error after clicking everything", GoldSplitDB.lastError and (GoldSplitDB.lastError.where .. ": " .. GoldSplitDB.lastError.err))

-- gear toggles, /gsplit setup shows, the game's own options page borrows the same content
slash("setup"); check(setup.shown, "/gsplit setup shows")
local panel = frame("GoldSplitOptionsPanel")
check(type(panel.OnCommit) == "function" and type(panel.OnRefresh) == "function" and type(panel.OnDefault) == "function", "options page has the hooks the game may call")
panel.scripts.OnShow(panel)
check(content.parent == panel and setup.shown == false, "Esc > Options page borrows the content and closes the setup window")
slash("setup")
check(content.parent == setup and setup.shown, "and the setup window takes it back")
slash("options blizzard"); check(OPENED ~= nil, "/gsplit options blizzard opens the game's page")

-- tooltips
TIPS = {}
for _, fr in ipairs(FRAMES) do if fr.scripts.OnEnter then fr.scripts.OnEnter(fr); fr.scripts.OnLeave(fr) end end
check(#TIPS >= 6, "tooltips on the main window buttons", #TIPS)
opt.tips = false; TIPS = {}
-- the minimap button keeps its tooltip, like the addon menu entry: it is how you learn its clicks
for _, fr in ipairs(FRAMES) do if fr.scripts.OnEnter and fr.frameName ~= "GoldSplitMinimapButton" then fr.scripts.OnEnter(fr) end end
check(#TIPS == 0, "tooltips can be switched off")
opt.tips = nil

-- addon menu button
opt.shown = true
GoldSplit_OnAddonCompartmentClick("GoldSplit", "LeftButton")
check(opt.hideAll == true, "addon menu left click hides all windows")
GoldSplit_OnAddonCompartmentClick("GoldSplit", "LeftButton")
check(opt.hideAll == nil, "and shows them again")
setup:Hide(); GoldSplit_OnAddonCompartmentClick("GoldSplit", "RightButton")
check(setup.shown, "addon menu right click opens setup")

for _, c in ipairs({ "routes", "farms", "drops", "raid", "goal", "runs", "best", "snap", "side", "ask", "lock", "lock", "compare", "compare", "preview", "preview", "" }) do
  local ok, err = pcall(slash, c); check(ok, "/gsplit " .. c, err)
end
local w, m = {}, {}
for k in pairs(WRITES) do w[#w + 1] = k end table.sort(w)
for k in pairs(MISSING) do m[#m + 1] = k end table.sort(m)
check(table.concat(w, ",") == "GoldSplitDB,GoldSplit_OnAddonCompartmentClick,GoldSplit_OnAddonCompartmentEnter,GoldSplit_OnAddonCompartmentLeave,SLASH_GOLDSPLIT1,SLASH_GOLDSPLIT2", "global writes are only GoldSplit's own", table.concat(w, ","))
check(#m == 0, "no undefined globals read", table.concat(m, ","))
done("D setup and robustness")
