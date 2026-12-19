dofile("t100_common.lua")
RESETS = 0
function ResetInstances() RESETS = RESETS + 1 end
HOOKS = {}
function hooksecurefunc(name, fn) HOOKS[name] = fn end
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
local function button(text) for _, fr in ipairs(FRAMES) do if fr.Label and strip(fr.Label.text) == text and fr.kind == "Button" then return fr end end end
local start = button("Start")
local reset = button("Reset")
check(start ~= nil and reset ~= nil, "Start and Reset buttons exist")
-- open world: Start becomes Pause and back
start.scripts.OnClick(start, "LeftButton")
check(strip(start.Label.text) == "Pause", "Start turns into Pause while the stopwatch runs", strip(start.Label.text))
start.scripts.OnClick(start, "LeftButton")
check(strip(start.Label.text) == "Start", "and back to Start when paused")
-- Reset: one click, one reset, nothing on its own
check(RESETS == 0, "no reset happens by itself")
reset.scripts.OnClick(reset, "LeftButton")
check(RESETS == 1, "left click on Reset resets the instances once", RESETS)
advance(120)
check(RESETS == 1, "and never again without another click", RESETS)
slash("reset"); check(RESETS == 2, "/gsplit reset does the same")
-- right click clears counters, no reset
start.scripts.OnClick(start, "LeftButton"); advance(30); start.scripts.OnClick(start, "LeftButton")
reset.scripts.OnClick(reset, "RightButton")
check(RESETS == 2 and (me().world.elapsed or 0) == 0, "right click clears the counters and resets nothing")
-- inside a dungeon: Stop, with a second click to confirm
enter(); advance(2)
check(strip(start.Label.text) == "Stop", "in a tracked run the button reads Stop", strip(start.Label.text))
reset.scripts.OnClick(reset, "LeftButton")
check(RESETS == 3 and not chatHas("You are inside a dungeon"), "Reset inside a dungeon is sent to the game too: the game decides", RESETS)
start.scripts.OnClick(start, "LeftButton")
check(strip(start.Label.text) == "Sure?" and me().runs[#me().runs].skip == nil, "first click only asks", strip(start.Label.text))
advance(6)
check(strip(start.Label.text) == "Stop", "the question times out")
start.scripts.OnClick(start, "LeftButton"); start.scripts.OnClick(start, "LeftButton")
check(me().runs[#me().runs].skip == true and strip(start.Label.text) == "Start", "second click stops tracking, button reads Start")
start.scripts.OnClick(start, "LeftButton")
check(me().runs[#me().runs].skip == nil and strip(start.Label.text) == "Stop", "Start tracks the run again")
kill("A", 1); advance(5); leave()
check(#me().runs[#me().runs].bosses == 1 and me().farms.Maraudon ~= nil, "a resumed run is recorded normally")
check(strip(start.Label.text) == "Start", "outside again the button is the stopwatch")
done("1.1.5 buttons")
