dofile("t100_common.lua")
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
slash("speedrun on")
GoldSplitDB.opt.srCycle = true
local hunter = me()

-- loop 1, the way it is really farmed: kill, log out inside, reset on the alt, log back in inside
enter(); advance(100); kill("A", 1); advance(200); kill("B", 2); advance(10)
-- on the alt: the hunter's loop is still running there
INSIDE = false
relog("Bubbi", "Banken", "WARRIOR")
local sp = frame("GoldSplitSplitsFrame")
check(sp and sp.shown, "loop timer follows onto the reset character")
check(sp and rows(sp):find("Exit & reset"), "the loop split is the row being timed", sp and rows(sp))
check(sp and sp.timing.on == true, "timer runs on the alt")
check(sp and strip(sp.Sub.text):find("Bubbi Hunter"), "it says whose run it is", sp and strip(sp.Sub.text))
check(me() ~= hunter and #(me().runs) == 0, "nothing recorded on the alt")
local t1 = sp and strip(sp.Timer.text)
advance(1); tick(0.1)
check(sp and strip(sp.Timer.text) ~= t1, "and it keeps counting", t1 .. " -> " .. (sp and strip(sp.Timer.text) or "?"))
INSIDE = false
fire("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
advance(20)
INSIDE = true
relog("Bubbi", "Hunter", "HUNTER")
check(me() == hunter, "back on the hunter")
local runs = hunter.runs
check(#runs == 2 and runs[1].closed and runs[1].splits["Exit & reset"], "loop 1 closed with its loop split", runs[1].splits["Exit & reset"])
check(runs[2].t1 == nil, "run 2 is live")
local loop1 = runs[1].splits["Exit & reset"]

-- loop 2, faster
advance(80); kill("A", 1); advance(180); kill("B", 2); advance(5)
INSIDE = false
relog("Bubbi", "Banken", "WARRIOR")
sp = frame("GoldSplitSplitsFrame")
check(sp and sp.shown and rows(sp):find("Exit & reset"), "alt view on loop 2", sp and rows(sp))
INSIDE = false
fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(10)
INSIDE = true
SOUNDS = {}
relog("Bubbi", "Hunter", "HUNTER")
sp = frame("GoldSplitSplitsFrame")
local loop2 = hunter.runs[2].splits["Exit & reset"]
check(loop2 and loop2 < loop1, "loop 2 timed and faster", tostring(loop2) .. " vs " .. tostring(loop1))
check(sp and strip(sp.Banner.text):find("NEW PB"), "NEW PB for the loop shown at the start of the next run", sp and strip(sp.Banner.text))
local chimed = false
for _, id in ipairs(SOUNDS) do if id == 878 then chimed = true end end
check(chimed, "chime for the loop PB")
local rt = hunter.records.Maraudon.routes["A > B > Exit & reset"]
check(rt and rt.runs == 2 and rt.pb.total == loop2, "loop route has both runs and the new best", rt and rt.runs)
check(hunter.records.Maraudon.routes["A > B"].runs == 2, "boss-only route kept alongside")

-- option off: the alt shows nothing
GoldSplitDB.opt.srCycle = false
advance(60); kill("A", 1); advance(150); kill("B", 2)
INSIDE = false
relog("Bubbi", "Banken", "WARRIOR")
sp = frame("GoldSplitSplitsFrame")
check(sp == nil or sp.shown == false, "no alt view with the option off")
-- a long break: nothing lingers
GoldSplitDB.opt.srCycle = true
advance(2); sp = frame("GoldSplitSplitsFrame")
check(sp and sp.shown, "alt view when switched on")
advance(1200)
check(sp.shown == false, "alt view ends after the session break")
done("C reset-alt loop")
