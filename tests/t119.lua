dofile("t100_common.lua")
RESETS = 0
function ResetInstances() RESETS = RESETS + 1 end
HOOKS = {}
function hooksecurefunc(name, fn) HOOKS[name] = function(...) return fn(...) end end
local realReset = ResetInstances
function ResetInstances() realReset(); if HOOKS.ResetInstances then HOOKS.ResetInstances() end end
UNREG = 0
load_addon()
for _, fr in ipairs(FRAMES) do
  local u = fr.UnregisterEvent
  fr.UnregisterEvent = function(self, ev, ...) if ev == "COMBAT_LOG_EVENT_UNFILTERED" then UNREG = UNREG + 1 end if u then return u(self, ev, ...) end end
end
GoldSplitDB.autoTrack.Maraudon = true
local function button(text) for _, fr in ipairs(FRAMES) do if fr.Label and strip(fr.Label.text) == text and fr.kind == "Button" then return fr end end end
local reset = button("Reset")

-- The report: zone out, click Reset straight away. GoldSplit only notices the zone change
-- 1.5 seconds later, and until then the button refused with "You are inside a dungeon".
enter(); kill("A", 1); advance(60)
INSIDE = false; fire("PLAYER_ENTERING_WORLD"); advance(0.4)
CHAT = {}
reset.scripts.OnClick(reset, "LeftButton")
check(RESETS == 1, "a click right after zoning out resets", RESETS)
check(not chatHas("You are inside a dungeon"), "and is not told it is still inside")
fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(4)
check(chatHas("Maraudon reset"), "the reset is confirmed and counted")
local n = 0; for _, e in ipairs(me().events) do if e[2] == "reset" then n = n + 1 end end
check(n == 1, "exactly one reset is logged", n)
enter(); advance(2)
local runs = me().runs
check(#runs == 2 and not runs[2].same, "the next entry is a new instance, not the same one", #runs)

-- slash command, same moment
kill("A", 1); advance(30)
INSIDE = false; fire("PLAYER_ENTERING_WORLD"); advance(0.2)
slash("reset")
check(RESETS == 2, "/gsplit reset right after zoning out resets too", RESETS)
advance(5)

-- no checks of our own: inside a dungeon the reset still goes to the game, which refuses it
enter(); advance(2); CHAT = {}
reset.scripts.OnClick(reset, "LeftButton")
check(RESETS == 3 and not chatHas("You are inside a dungeon"), "inside: the reset is sent anyway, GoldSplit blocks nothing", RESETS)
fire("CHAT_MSG_SYSTEM", "Cannot reset Maraudon.  There are players still inside the instance."); advance(4)
check(chatHas("did not reset"), "and the game's refusal is passed on", table.concat(CHAT, " | "):sub(1, 200))
-- every click is one call to the game, whatever GoldSplit believes about where you are
for i = 1, 5 do reset.scripts.OnClick(reset, "LeftButton") end
check(RESETS == 8, "five clicks, five resets sent", RESETS)

-- the game refusing is said plainly, and nothing is counted
leave(); advance(5); CHAT = {}
local before = 0; for _, e in ipairs(me().events) do if e[2] == "reset" then before = before + 1 end end
reset.scripts.OnClick(reset, "LeftButton")
fire("CHAT_MSG_SYSTEM", "Cannot reset Maraudon.  There are players still inside the instance."); advance(4)
local after = 0; for _, e in ipairs(me().events) do if e[2] == "reset" then after = after + 1 end end
check(after == before, "a reset the game refused is not counted", after - before)
check(chatHas("did not reset"), "and GoldSplit says the game refused", table.concat(CHAT, " | "):sub(1, 300))

check(UNREG == 0, "leaving a dungeon no longer touches the combat log (Forever blocks it)", UNREG)
done("1.1.11 reset straight after zoning out")
