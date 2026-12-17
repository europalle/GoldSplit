dofile("t100_common.lua")
-- an existing save from before 1.1 keeps what it had
GoldSplitDB = { version = "1.0.1", tracked = { [15846] = "Salt Shaker" }, opt = {}, goal = { amount = 4000000 } }
load_addon()
local opt = GoldSplitDB.opt
check(opt.export == true, "an older save keeps recording", tostring(opt.export))
check(chatHas("Updated to v1%.1%."), "update line")
check(GoldSplitDB.tracked[15846] == "Salt Shaker", "its cooldown reminder is kept")
check(me().gear ~= nil and me().stats ~= nil, "gear and stats recorded as before")
CHAT = {}
slash("raid")
check(#GoldSplitDB.raid == 12 and chatHas("Raid ready"), "its checklist is the one it started with", #GoldSplitDB.raid)
enter(); advance(20); kill("A", 1); leave()
local k = {} for _, e in ipairs(me().events) do k[e[2]] = true end
check(k.boss and k.pull and k.leave, "detailed event log as before")
-- next login: still the same, and a choice made later sticks
relog("Bubbi", "Hunter", "HUNTER")
check(GoldSplitDB.opt.export == true and #GoldSplitDB.raid == 12, "unchanged on the next login")
GoldSplitDB.opt.export = false
relog("Bubbi", "Hunter", "HUNTER")
check(GoldSplitDB.opt.export == false, "switching it off sticks")
-- an older save that never opened the checklist, then clears it: stays empty
GoldSplitDB = { version = "1.0.1", opt = {} }
FRAMES = {}; load_addon()
slash("raid clear"); relog("Bubbi", "Hunter", "HUNTER"); CHAT = {}; slash("raid")
check(#GoldSplitDB.raid == 0 and chatHas("checklist is empty"), "a cleared checklist is not refilled")
done("1.1 existing save")
