dofile("t100_common.lua")
local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
local function kinds(c) local k = {} for _, e in ipairs(c.events) do k[e[2]] = (k[e[2]] or 0) + 1 end return k end
local LOOT = "You receive loot: |cffffffff|Hitem:7067::::|h[Elemental Earth]|h|r."

-- 1. a fresh install: nothing personal is recorded
load_addon()
local opt = GoldSplitDB.opt
check(opt.export == false, "character export off on a fresh install", tostring(opt.export))
check(chatHas("is on%. Walk into a dungeon"), "welcome line for a new install")
check(not chatHas("Updated to"), "no update line for a new install")
check(count(GoldSplitDB.tracked) == 0, "no cooldown tracked by default", count(GoldSplitDB.tracked))
check(not chatHas("Salt Shaker"), "nothing about a salt shaker")
enter(); advance(30); fire("CHAT_MSG_LOOT", LOOT); MONEY = MONEY + 500; fire("PLAYER_MONEY"); kill("A", 1); advance(5); leave()
fire("TRAINER_SHOW"); advance(3); fire("TRADE_SKILL_SHOW"); advance(3); fire("PLAYER_EQUIPMENT_CHANGED"); advance(3)
local c = me()
local k = kinds(c)
check(k.enter == 1 and count(k) == 1, "event log holds only what the addon reads", (function() local o = {} for n, v in pairs(k) do o[#o + 1] = n .. "=" .. v end return table.concat(o, ",") end)())
check(c.gear == nil and c.stats == nil and c.professions == nil and c.trainer == nil and count(c.recipes) == 0 and #c.goldLog == 0, "no gear, stats, professions, recipes, trainer list or gold log")
check(c.money == MONEY, "gold still known for the gold goal", c.money)
check(#c.runs == 1 and c.runs[1].value == 7500 and c.runs[1].coin == 500, "runs and loot still tracked", c.runs[1].value)
check(c.bags ~= nil, "bag counts kept (the checklist needs them)")
-- the checklist starts empty and says how to fill it
CHAT = {}
slash("raid")
check(chatHas("The checklist is empty"), "empty checklist explains itself", CHAT[#CHAT])
slash("raid add |cffffffff|Hitem:8170::::|h[Rugged Leather]|h|r 5")
check(#GoldSplitDB.raid == 1 and GoldSplitDB.raid[1].qty == 5, "an item can be added by link")
slash("raid"); check(chatHas("Raid ready: 0 of 1"), "and is checked", CHAT[#CHAT])
slash("raid clear"); check(#GoldSplitDB.raid == 0, "raid clear empties it")
-- cooldown reminders by link
slash("track |cffffffff|Hitem:15846::::|h[Salt Shaker]|h|r")
check(GoldSplitDB.tracked[15846] ~= nil, "track by item link")
slash("untrack 15846"); check(GoldSplitDB.tracked[15846] == nil, "untrack")
slash("track"); check(chatHas("Cooldown reminders: none"), "track with nothing lists the reminders", CHAT[#CHAT])

-- 2. switching the export on records; the delete button removes it again, in two clicks
opt.export = true
fire("PLAYER_EQUIPMENT_CHANGED"); advance(3); MONEY = MONEY + 1; fire("PLAYER_MONEY")
check(c.gear ~= nil and #c.goldLog > 0 and kinds(c).money == 1, "export on: details are recorded")
slash("options")
local wipe; for _, fr in ipairs(FRAMES) do if fr.Label and strip(fr.Label.text) == "Delete recorded details" then wipe = fr end end
check(wipe ~= nil, "delete button exists")
wipe.scripts.OnClick(wipe, "LeftButton")
check(c.gear ~= nil and strip(wipe.Label.text):find("Click again"), "first click only arms it")
wipe.scripts.OnClick(wipe, "LeftButton")
k = kinds(c)
check(c.gear == nil and #c.goldLog == 0 and k.money == nil and k.enter == 1, "second click deletes the details and keeps what the addon needs")
check(#c.runs == 1 and c.farms.Maraudon ~= nil and c.records.Maraudon ~= nil, "runs, farms and records untouched")
opt.export = false

-- 3. prices: Auctionator when TradeSkillMaster is not there, vendor price when neither is
local texts = {}
for _, fr in ipairs(FRAMES) do for _, fs in ipairs(fr.fs or {}) do if strip(fs.text):find("^Item prices") then texts[#texts + 1] = strip(fs.text) end end end
check(texts[1] and texts[1]:find("TradeSkillMaster"), "setup names the price source", texts[1])
relog("Bubbi", "Hunter", "HUNTER")
check(not chatHas("No auction addon found"), "no price hint while an auction addon is loaded")
local tsm = TSM_API
TSM_API = nil
local asked
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(caller, id) asked = caller; return id == 7067 and 2222 or nil end } } }
GoldSplitDB.autoTrack.Maraudon = true
advance(200)   -- past the price cache
enter(); fire("CHAT_MSG_LOOT", LOOT); advance(2)
local r = me().runs[#me().runs]
check(r.value == 2222 and asked == "GoldSplit", "Auctionator price used when TradeSkillMaster is absent", r.value)
leave()
Auctionator = nil
advance(200)
enter(); fire("CHAT_MSG_LOOT", LOOT); advance(2)
r = me().runs[#me().runs]
check(r.value == 400, "vendor price when neither is installed", r.value)
leave()
CHAT = {}
relog("Bubbi", "Hunter", "HUNTER")
check(chatHas("No auction addon found"), "one hint that prices are vendor only")
CHAT = {}
relog("Bubbi", "Hunter", "HUNTER")
check(not chatHas("No auction addon found"), "the hint is not repeated")
TSM_API = tsm

-- 4. gold only from characters on the same realm
GoldSplitDB.chars["Other Guy - Normal"] = { realm = "Normal", money = 99990000, bags = { items = { [8170] = 50 } } }
GoldSplitDB.chars["Old Alt - "] = { money = 10000 }   -- saved before realms were recorded
CHAT = {}
slash("goal 500")
check(chatHas("You have 71g") and not chatHas("9999g"), "gold goal ignores another realm and keeps old entries", CHAT[#CHAT])

-- 5. skinning in another language
SPELLNAMES = { [8613] = "Kuerschnerei", [99999] = "Kuerschnerei", [1234] = "Schiessen" }
function GetSpellInfo(id) return SPELLNAMES[id] end
GoldSplitDB.autoTrack.Maraudon = true
enter()
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 99999)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 1234)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 8617)
check(me().runs[#me().runs].skins == 2, "skinning recognised by its name in the client's language", me().runs[#me().runs].skins)
leave()
done("1.1 fresh install")
