dofile("t100_common.lua")
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
slash("speedrun on")
local function instances()
  local fr = frame("GoldSplitFrame")
  for i, fs in ipairs(fr.fs) do if strip(fs.text) == "Instances:" then return (strip(fr.fs[i + 1].text):gsub("^~", "")) end end
end
local function reset() fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6) end
local function run(a, b) enter(); advance(a or 60); kill("A", 1); advance(b or 60); kill("B", 2); advance(5); leave() end

-- walking back into an instance that was not reset is not a new instance
run(); advance(2)
check(instances():find("^1/5"), "one real run is one instance", instances())
CHAT = {}
enter(); advance(10); leave(); advance(2)
check(instances():find("^1/5"), "walking back in without a reset does not count", instances())
check(not chatHas("Maraudon #"), "no summary line for a walk-through", CHAT[#CHAT])
check(me().farms.Maraudon.sessions == 1, "and it is not a farm run", me().farms.Maraudon.sessions)
check(me().records.Maraudon.runs == 1, "nor an attempt", me().records.Maraudon.runs)
enter(); advance(10); leave(); enter(); advance(10); leave(); advance(2)
check(instances():find("^1/5"), "however often", instances())
-- after a real reset the next entry counts, and the run number carries on from the last real run
reset(); CHAT = {}
run(); advance(2)
check(instances():find("^2/5"), "after a reset the next entry counts", instances())
check(chatHas("Maraudon #2:"), "run numbers skip the walk-throughs", CHAT[#CHAT])

-- the warning: once when the limit is reached, not on every entry
for i = 3, 4 do reset(); run() end
check(not chatHas("of 5 this hour"), "no warning below the limit")
reset(); CHAT = {}
enter()
check(chatHas("Instance 5 of 5 this hour"), "every instance followed a reset message, so the count is exact and the fifth is said at the door", CHAT[#CHAT])
advance(60); kill("A", 1); leave()
CHAT = {}
enter(); advance(5); leave(); enter(); advance(5); leave()
check(not chatHas("of 5 this hour") and not chatHas("6 of 5"), "not repeated on walking back in", CHAT[#CHAT])
check(instances():find("^5/5"), "count stays at 5", instances())
-- the slot-free ping only while waiting outside
enter()
RAIDNOTICE = {}; CHAT = {}
advance(3700)
check(not chatHas("slot is free again"), "no ping while inside a dungeon")
leave()

-- a reset this account never saw: a boss that was already dead proves the instance is new
advance(4000)
run(); advance(2)
local n1 = instances()
enter()
check(me().runs[#me().runs].same == true, "entered as the same instance")
advance(60); kill("A", 1); advance(2)
check(me().runs[#me().runs].same == nil and instances():find("^2/5"), "a boss alive again proves a new instance, and it is counted", instances())
leave()

-- the loop split closes on a fresh instance, stepping over walk-throughs of the old one
advance(4000)
GoldSplitDB.opt.srCycle = true
run()
local a = me().runs[#me().runs]
enter(); advance(8); leave()
check(a.splits["Exit & reset"] == nil, "walking back in does not close the loop")
reset(); enter(); advance(2)
check(a.splits["Exit & reset"] ~= nil, "the next fresh instance closes it", a.splits["Exit & reset"])
leave()

-- entries logged by earlier versions this hour are repaired at login
advance(4000)
local ev = me().events
local t = GetServerTime()
ev[#ev + 1] = { t - 3000, "enter", "Zul'Farrak", 209 }
ev[#ev + 1] = { t - 2900, "enter", "Zul'Farrak", 209 }
ev[#ev + 1] = { t - 2800, "enter", "Zul'Farrak", 209 }
ev[#ev + 1] = { t - 2000, "reset", "Zul'Farrak" }
ev[#ev + 1] = { t - 1900, "enter", "Zul'Farrak", 209 }
ev[#ev + 1] = { t - 1800, "enter", "Zul'Farrak", 209 }
relog("Bubbi", "Hunter", "HUNTER")
check(instances():find("^2/5"), "this hour's repeats from an older version are repaired", instances())
done("1.1.1 instances")
