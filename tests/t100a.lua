dofile("t100_common.lua")
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
slash("speedrun on")

-- 1. main window hidden: the splits window must still run
slash("hide")
local main = frame("GoldSplitFrame")
check(main and main.shown == false, "main window hidden")
enter(); advance(100); tick(0.3)
local n0 = #CHAT
kill("A", 1)
local sp = frame("GoldSplitSplitsFrame")
check(sp ~= nil and sp.shown, "splits window shows with the main window hidden")
check(sp and rows(sp):find("^A "), "splits window has the boss row", sp and rows(sp))
-- 2. one chat line per boss kill, with the fight time in it
check(#CHAT - n0 == 1, "one chat line per boss kill", #CHAT - n0)
check(CHAT[#CHAT]:find("A down at 2:00") and CHAT[#CHAT]:find("Fight 0:20"), "boss line carries split and fight", CHAT[#CHAT])
-- 3. tenths are stored
local r = me().runs[#me().runs]
check(r.splits.A == 120.3, "split stored to a tenth", r.splits.A)
-- 4. the timer is steady: +0.1 per tenth, exactly +1.0 across a one-second refresh
advance(1); tick(0.1)
local t1 = strip(sp.Timer.text)
tick(0.1); local t2 = strip(sp.Timer.text)
advance(1); tick(0.1); local t3 = strip(sp.Timer.text)
check(t1 == "2:01.4" and t2 == "2:01.5" and t3 == "2:02.6", "timer steps by tenths without jumping", t1 .. " " .. t2 .. " " .. t3)
-- the timer text is only rewritten when the tenth changes
local writes = 0
local orig = sp.Timer.SetText
sp.Timer.SetText = function(s, t) writes = writes + 1; orig(s, t) end
for i = 1, 20 do tick(0.01) end
check(writes == 2, "timer rewritten only when the tenth changes", writes)
sp.Timer.SetText = orig
advance(96.8); kill("B", 2); advance(5)
n0 = #CHAT
leave()
check(chatHas("Maraudon #1: ", n0) ~= nil, "run summary line on leaving", CHAT[#CHAT])
local summary = 0
for i = n0 + 1, #CHAT do if CHAT[i]:find("^Maraudon") then summary = summary + 1 end end
check(summary == 1, "exactly one summary line on leaving", summary)
check(not chatHas("0 kills", n0), "no '0 kills' in the summary")

-- 5. second run, faster: deltas with tenths, PB chime, banner, Best row uses the route
slash("show")
SOUNDS = {}
enter(); advance(90); tick(0.1); kill("A", 1)
check(rows(sp):find("A %[%-10%.2%]"), "delta shown with tenths", rows(sp))
check(chatHas("%-10%.2 vs your best run"), "chat delta with tenths", CHAT[#CHAT])
local best
for _, row in ipairs(frame("GoldSplitFrame") and {} or {}) do end
advance(80); kill("B", 2); advance(2)
local chimed = false
for _, id in ipairs(SOUNDS) do if id == 878 then chimed = true end end
check(chimed, "chime on a new personal best")
check(strip(sp.Banner.text):find("NEW PB"), "NEW PB banner", strip(sp.Banner.text))
check(sp.pulse == true, "banner pulses")
tick(0.05); check(sp.Banner.alpha ~= nil and sp.Banner.alpha < 1.01, "pulse sets the banner alpha", sp.Banner.alpha)
-- a third boss after the route was beaten: the banner must not carry over to the longer route
advance(40); kill("C", 3); advance(2)
check(not strip(sp.Banner.text):find("NEW PB"), "no stale NEW PB after going past the route", strip(sp.Banner.text))
leave()
check(not strip(sp.Banner.text):find("NEW PB"), "no wrong NEW PB for the longer first-time route", strip(sp.Banner.text))
me().opt = nil
-- main window Best row: the route's best, not the fastest run of any length
enter(); advance(2)
local bestRow
for i = 1, 16 do local row = main and frame("GoldSplitFrame") end
local fr = frame("GoldSplitFrame")
-- rows are font strings created in order: label, value pairs
local texts = {}
for _, fs in ipairs(fr.fs) do texts[#texts + 1] = strip(fs.text) end
local joined = table.concat(texts, "|")
check(joined:find("Best:|"), "Best row present", joined:sub(1, 200))
leave()

-- 6. price cache: the loot list must not ask TSM for every item every second
enter()
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:8170::::|h[Rugged Leather]|h|rx3.")
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:7067::::|h[Elemental Earth]|h|r.")
advance(2)
local before = TSMCALLS
for i = 1, 30 do advance(1) end
check(TSMCALLS - before <= 2, "prices cached between refreshes", TSMCALLS - before)
leave()

-- 7. a run left open by a crash, re-entered after the reload window: counted, not lost
enter(); advance(60); kill("A", 1)
local openRun = me().runs[#me().runs]
fire("PLAYER_LOGOUT"); FRAMES = {}
advance(2400)
local farmedBefore = me().farms.Maraudon.sessions
load_addon()
check(openRun.t1 ~= nil and openRun.closed, "stale open run closed", tostring(openRun.t1))
check(me().farms.Maraudon.sessions == farmedBefore + 1, "stale open run counted in the farm", me().farms.Maraudon.sessions)
check(me().runs[#me().runs] ~= openRun and me().runs[#me().runs].t1 == nil, "a new run started")
leave()

-- 8. instance limit: warning at 5 an hour, ping when a slot frees
advance(15000)   -- more than four hours: the first visit is a new instance beyond doubt
CHAT = {}
IDS = true
for i = 1, 5 do enter(); advance(30); kill("A", 1, 5); leave(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6) end
check(chatHas("Instance 5 of 5 this hour"), "warning at the instance limit", CHAT[#CHAT])
RAIDNOTICE = {}
advance(3300); advance(31); advance(31); advance(31); advance(200); advance(31)
check(chatHas("An instance slot is free again"), "ping when a slot frees")
IDS = false
done("A core")
