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
local function reset() HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(3) end
local function run() enter(); kill("A", 1); advance(5); leave() end

-- 1. the first visit in hours is a new instance, and that is sure
enter()
local e = enters()
check(e[#e][5] == nil and e[#e][7] == "sure" and instances():find("^1/5"), "the first visit: 1/5, exact", instances())

-- 2. Seen in the game (21 Dec 2026): inside one Zul'Farrak visit every looted mob had
-- another id in its GUID. Versions 1.2.0 to 1.2.4 took that id for the instance and flagged
-- every run. GUIDs are no longer read: whatever they say, nothing changes.
local n = 0
UnitGUID = function() n = n + 1; return "Creature-0-" .. (27000 + n) .. "-349-" .. (3182379 + n * 7717) .. "-7271-036CC0B8C7" end
GetNumLootItems = function() return 2 end
GetLootSourceInfo = function() n = n + 1; return "Creature-0-" .. (33000 + n) .. "-349-" .. (895825 + n * 991) .. "-7272-3BFF17B874", 1 end
for i = 1, 8 do fire("PLAYER_TARGET_CHANGED"); fire("UPDATE_MOUSEOVER_UNIT"); fire("LOOT_OPENED"); advance(1) end
local r = me().runs[#me().runs]
check(r.uid == nil and r.uidBad == nil and r.uidLooks == nil, "mobs with different ids in their GUIDs: nothing is read from them")
check(instances():find("^1/5") and e[#e][7] == "sure", "and the count stays exact", instances())
kill("A", 1); advance(5); leave()

-- 3. walking back in alone, soon, with no reset: the same instance, sure
enter(); advance(5); leave()
e = enters()
check(e[#e][5] == "same" and e[#e][7] == "sure" and instances():find("^1/5"), "back in without a reset: the same instance, still 1/5, exact", instances())

-- 4. a reset the game confirmed: the line carries the count, and the next visit is a sure new one
CHAT = {}
reset()
check(chatHas("Maraudon reset%. Instances this hour: 1 of 5%."), "exact count: the reset line says it", CHAT[#CHAT])
run()
e = enters()
check(e[#e][5] == nil and e[#e][7] == "sure" and instances():find("^2/5"), "after a reset message: a new instance, 2/5, exact", instances())

-- 5. the limit is said at the door, once, when the count is exact
for i = 3, 4 do reset(); run() end
reset()
CHAT = {}
enter()
check(chatHas("Instance 5 of 5 this hour"), "the fifth instance is said as you walk in", CHAT[#CHAT])
local said = 0; advance(5); for _, l in ipairs(CHAT) do if l:find("Instance 5 of 5") then said = said + 1 end end
check(said == 1 and instances():find("^5/5"), "once, and the window says 5/5", instances())
kill("A", 1); advance(5); leave()

-- 6. a reset the game never confirmed: counted, but not sure
advance(7300)                                -- everything above ages out
enter(); advance(5); leave()                 -- a gap of two hours with no reset seen: worked out
e = enters()
check(e[#e][5] == nil and e[#e][7] == nil and instances():find("^~1/5"), "two hours later with no reset seen: a new instance, marked as worked out", instances())
advance(7300)
reset(); run()
check(instances():find("^1/5"), "a reset message makes it exact again", instances())
HOOKS.ResetInstances(); advance(4)           -- no answer from the game: taken for a silent reset
local resets, silent = 0, 0
for _, x in ipairs(me().events) do if x[2] == "reset" then resets = resets + 1; if x[4] ~= "msg" then silent = silent + 1 end end end
check(silent == 1 and resets >= 2, "the silent reset is on the books, and not as a message", silent)
enter()
e = enters()
check(e[#e][5] == nil and e[#e][7] == nil and instances():find("^~2/5"), "the visit after a silent reset: counted as new, marked as worked out", instances())
kill("A", 1); advance(5); leave()
CHAT = {}
reset()
check(chatHas("Maraudon reset%.$") and not chatHas("Instances this hour"), "not exact: the reset line gives no count", CHAT[#CHAT])

-- 7. in a group someone else can reset: walking back in is not sure
advance(7300)
reset(); run()
check(instances():find("^1/5"), "alone again and exact", instances())
IsInGroup = function() return true end
enter(); advance(5); leave()
e = enters()
check(e[#e][5] == "same" and e[#e][7] == nil and instances():find("^~1/5"), "in a group, back in without a reset: taken for the same instance, marked as worked out", instances())
IsInGroup = nil

-- 8. an id left by an older version is not taken for "sure"
advance(7300)
reset(); enter()
e = enters()
e[#e][7] = "3182379"
advance(2)
check(instances():find("^~1/5"), "an entry carrying an old instance id counts as worked out", instances())
check(GoldSplitDB.lastError == nil, "no internal error", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
done("1.3.0 instances counted from resets, not from ids")
