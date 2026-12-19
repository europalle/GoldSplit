dofile("t100_common.lua")
HOOKS = {}
function ResetInstances() end
function hooksecurefunc(name, fn) HOOKS[name] = fn end
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
local function resets() local n = 0 for _, e in ipairs(me().events) do if e[2] == "reset" then n = n + 1 end end return n end
-- the reset command before any dungeon was entered: nothing to reset, nothing counted
for i = 1, 4 do HOOKS.ResetInstances(); advance(7) end
check(resets() == 0, "reset command with no instance to reset counts nothing", resets())
check(not chatHas(" reset"), "and says nothing in chat")
IDS = true; enter(); advance(60); leave(); IDS = false
-- a real reset: command, then the game's message
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(3)
check(resets() == 1, "a real reset counts once, not once for the command and once for the message", resets())
check(chatHas("Maraudon reset%. Instances this hour: 1 of 5%."), "chat line uses the same count as the window", CHAT[#CHAT])
-- spamming the command afterwards
for i = 1, 5 do HOOKS.ResetInstances(); advance(6) end
check(resets() == 1, "spamming afterwards counts nothing", resets())
-- a reset done by someone else (no command here), message only
advance(10); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
check(resets() == 2, "message alone still counts", resets())
-- a message the addon may not read, right after the command: taken as the reset
advance(10); HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", {}); advance(3)
check(resets() == 3, "unreadable message after the command counts once", resets())
-- an unreadable message with no command: ignored
advance(10); fire("CHAT_MSG_SYSTEM", {})
check(resets() == 3, "unreadable message without the command is ignored", resets())
-- other system messages: ignored
fire("CHAT_MSG_SYSTEM", "Kaspara Bank has gone offline.")
check(resets() == 3, "other system messages ignored", resets())
-- a new run after the real reset is its own run
enter(); advance(30); leave()
check(#me().runs == 2, "next entry is a new run", #me().runs)
done("1.0.1 resets")
