dofile("t100_common.lua")
function ResetInstances() end
HOOKS = {}
function hooksecurefunc(name, fn) HOOKS[name] = fn end
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
local function instances()
  local fr = frame("GoldSplitFrame")
  for i, fs in ipairs(fr.fs) do if strip(fs.text) == "Instances:" then return strip(fr.fs[i + 1].text) end end
  return ""
end
local function enters() local t = {}; for _, e in ipairs(me().events) do if e[2] == "enter" then t[#t + 1] = e end end; return t end
local function look() fire("PLAYER_TARGET_CHANGED"); advance(1) end
IDS = true

-- 1. the id is read from the first mob seen, and the count is exact from then on
INSIDE = true; fire("PLAYER_ENTERING_WORLD"); advance(3)
check(instances():find("^~1/5"), "before any mob is seen the count is marked as worked out", instances())
look()
local e = enters()
check(e[#e][7] == "100" and me().runs[#me().runs].uid == "100", "the instance id is read from a creature's GUID", tostring(e[#e][7]))
check(instances():find("^1/5"), "and the count is exact", instances())
kill("A", 1); advance(5); leave()

-- 2. walking back in without a reset: same id, same instance
enter(); advance(5); leave()
e = enters()
check(e[#e][5] == "same" and instances():find("^1/5"), "same id: the same instance, not counted again", instances())

-- 3. GoldSplit believes a reset happened that did not: the id still says same instance
HOOKS.ResetInstances(); advance(4)          -- no answer from the game, taken for a silent reset
local resets = 0; for _, x in ipairs(me().events) do if x[2] == "reset" then resets = resets + 1 end end
check(resets == 1, "a reset is on the books that the game never carried out", resets)
enter(); advance(5)
e = enters()
check(e[#e][5] == "same" and me().runs[#me().runs].same == true and instances():find("^1/5"), "the id overrules it: still the same instance, still 1", instances())
leave()

-- 4. a new instance nobody told GoldSplit about (reset by someone else): new id, counted
ZUID = ZUID + 1
enter(); advance(5)
e = enters()
check(e[#e][5] == nil and e[#e][7] == "101" and instances():find("^2/5"), "a new id is a new instance even with no reset seen", instances())
kill("A", 1); advance(5); leave()

-- 5. the reset line carries the count only when it is exact
CHAT = {}
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(3)
check(chatHas("Maraudon reset%. Instances this hour: 2 of 5%."), "exact count: the reset line says it", CHAT[#CHAT])

-- 6. the limit: said when the fifth id is read, once
for i = 3, 4 do enter(); kill("A", 1); advance(5); leave(); HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(3) end
CHAT = {}
INSIDE = true; fire("PLAYER_ENTERING_WORLD"); advance(3)
check(not chatHas("Instance 5 of 5"), "the fifth entry: nothing said before its id is known", CHAT[#CHAT])
look()
check(chatHas("Instance 5 of 5 this hour"), "said once the id confirms a fifth instance", CHAT[#CHAT])
local said = 0; look(); look(); for _, l in ipairs(CHAT) do if l:find("Instance 5 of 5") then said = said + 1 end end
check(said == 1, "and only once", said)
check(instances():find("^5/5"), "window: 5/5, exact", instances())
leave()

-- 7. GUIDs that must teach nothing
advance(7300)                                -- everything above ages out
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(3)
local realGUID = UnitGUID
INSIDE = true; fire("PLAYER_ENTERING_WORLD"); advance(3)
UnitGUID = function() return "Creature-0-1-1-555-5411-000" end; look()      -- a mob from another map (outside the door)
check(me().runs[#me().runs].uid == nil, "a mob from another map is ignored")
UnitGUID = function() return "Player-4477-00ABCDEF" end; look()
UnitGUID = function() return "Pet-0-1-349-777-1234-000" end; look()
UnitGUID = function() return nil end; look()
UnitGUID = function() return 12345 end; look()
SECRETV = setmetatable({}, { __index = function() error("secret") end, __tostring = function() error("secret") end })
issecretvalue = function(v) return rawequal(v, SECRETV) end
UnitGUID = function() return SECRETV end; look()
UnitGUID = function() error("blocked") end; look()
check(me().runs[#me().runs].uid == nil and instances():find("^~1/5"), "players, pets, nothing, numbers, secret values and errors teach nothing", instances())
check(GoldSplitDB.lastError == nil, "and cause no error", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
-- the corpse you loot tells it too
GetNumLootItems = function() return 2 end
GetLootSourceInfo = function(slot) return "Creature-0-1-349-" .. ZUID .. "-7273-0000AA", 1 end
fire("LOOT_OPENED"); advance(1)
check(me().runs[#me().runs].uid == tostring(ZUID) and instances():find("^1/5"), "the id is read from a looted corpse as well", instances())
UnitGUID = realGUID

-- 8. two different ids inside one instance: the id is not trusted, the count is worked out again
local z = ZUID; ZUID = ZUID + 50; look(); ZUID = z
check(me().runs[#me().runs].uid == nil and me().runs[#me().runs].uidBad == true and instances():find("^~1/5"), "two ids in one instance: back to the worked-out count, marked", instances())
leave()
CHAT = {}
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(3)
check(chatHas("Maraudon reset%.$") and not chatHas("Instances this hour"), "not exact: the reset line gives no count", CHAT[#CHAT])
check(GoldSplitDB.lastError == nil, "no internal error", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
done("1.2.0 instances told apart by their id")
