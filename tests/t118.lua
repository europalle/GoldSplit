dofile("t100_common.lua")
HOOKS = {}
function ResetInstances() end
function hooksecurefunc(name, fn) HOOKS[name] = fn end
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
local function instances()
  local fr = frame("GoldSplitFrame")
  for i, fs in ipairs(fr.fs) do if strip(fs.text) == "Instances:" then return (strip(fr.fs[i + 1].text):gsub("^~", "")) end end
end
local function resets() local n = 0 for _, e in ipairs(me().events) do if e[2] == "reset" then n = n + 1 end end return n end
local function run(len) enter(); advance(len or 600); kill("A", 1); advance(5); leave() end
local T0 = T

-- 1. a reset the game carries out without a message
run(600)                                   -- instance 1: in at 0:00, out at about 0:10
local out1 = T
CHAT = {}
HOOKS.ResetInstances(); advance(3)
check(resets() == 1, "a reset with no message from the game is counted", resets())
check(chatHas("Maraudon reset %(the game sent no message%)"), "and the chat line says so", CHAT[#CHAT])
for i = 1, 4 do HOOKS.ResetInstances(); advance(3) end
check(resets() == 1, "pressing Reset again counts nothing: there is nothing left to reset", resets())
run(600)
check(instances():find("^2/5"), "the run after a silent reset is a new instance", instances())

-- 2. a reset the game refuses is not counted
CHAT = {}
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Cannot reset Maraudon.  There are players still inside the instance."); advance(3)
check(resets() == 1, "a refused reset is not counted", resets())
enter(); advance(20); leave()
check(instances():find("^2/5"), "and walking back in is the same instance", instances())

-- 3. the hour runs from leaving, not from entering
for i = 3, 5 do HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6); run(600) end
check(instances():find("^5/5"), "five instances", instances())
-- one hour after ENTERING the first: still five, because it was left ten minutes later
advance((T0 + 3600 + 30) - T)
check(instances():find("^5/5"), "an hour after entering the first run its slot is still taken", instances())
local left = (out1 + 3600) - T
check(left > 0 and left < 700, "test is inside the gap between the two rules", left)
local shown = instances():match("%((.-)%)")
check(shown ~= nil and shown ~= "0:00", "the row shows time until the slot frees", instances())
-- one hour after LEAVING the first: four
advance(left + 5)
check(instances():find("^4/5"), "an hour after leaving it the slot is free", instances())

-- 4. while inside an instance its slot cannot free
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6)
enter(); advance(3700)
check(tonumber(instances():match("^(%d)")) >= 1, "the instance you are standing in always counts", instances())
leave()

-- 5. the game says full while GoldSplit's count is lower: take the game's word
advance(2 * 3600)
check(instances() == nil or instances():find("^0/5"), "nothing left after two hours", instances())
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6)
run(300)
CHAT = {}
fire("CHAT_MSG_SYSTEM", "You have entered too many instances recently.")
check(chatHas("The game says you are at the instance limit"), "the game's refusal is noticed", CHAT[#CHAT])
check(instances():find("^5/5"), "and the row shows 5 of 5", instances())
fire("UI_ERROR_MESSAGE", 1, "You have entered too many instances recently.")
local n = 0; for _, l in ipairs(CHAT) do if l:find("at the instance limit") then n = n + 1 end end
check(n == 1, "said once, not for every refusal", n)
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6)
enter(); advance(5)
check(not instances():find("^5/5"), "once the game lets you in, its word is dropped", instances())
leave()

-- 6. logging out inside stamps the instance
HOOKS.ResetInstances(); fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6)
enter(); advance(100); fire("PLAYER_LOGOUT")
local last; for _, e in ipairs(me().events) do if e[2] == "enter" and e[5] ~= "same" then last = e end end
check(last and last[6] == T, "logging out inside notes when you were last in it", last and last[6])
check(GoldSplitDB.lastError == nil, "no error recorded", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
done("1.1.8 instance clock")
