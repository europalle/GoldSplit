dofile("t100_common.lua")
-- made at ADDON_LOADED, before login, with nothing saved yet
do
  local chunk = assert(loadfile("../GoldSplit.lua")); chunk("GoldSplit")
  fire("ADDON_LOADED", "SomethingElse"); check(frame("GoldSplitMinimapButton") == nil, "another addon loading does not make the button")
  fire("ADDON_LOADED", "GoldSplit")
  local early = frame("GoldSplitMinimapButton")
  check(early ~= nil and early.icon ~= nil, "the button exists before login, with an icon field")
  fire("PLAYER_LOGIN"); advance(5); advance(5)
  local n = 0; for _, fr in ipairs(FRAMES) do if fr.frameName == "GoldSplitMinimapButton" then n = n + 1 end end
  check(n == 1, "login does not make a second one", n)
  check(GoldSplitDB.lastError == nil, "no error on that path", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
  FRAMES = {}; GoldSplitDB = nil
end
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
-- minimap button: exists, named, child of the minimap, wide enough for button collectors
local b = frame("GoldSplitMinimapButton")
check(b ~= nil and b.kind == "Button" and b.parent == Minimap, "minimap button is a named Button on the Minimap")
check(b and b.width == 31 and b.shown, "31 wide and shown", b and b.width)
local before = GoldSplitDB.opt.hideAll
b.scripts.OnClick(b, "LeftButton")
check((GoldSplitDB.opt.hideAll and true or false) ~= (before and true or false), "left click toggles every window")
b.scripts.OnClick(b, "LeftButton")
b.scripts.OnEnter(b); check(TIPS[#TIPS] == "GoldSplit", "tooltip shows", TIPS[#TIPS])
-- drag moves it and remembers the angle
b.scripts.OnDragStart(b); b.scripts.OnUpdate(b, 0.1); b.scripts.OnDragStop(b)
check(type(GoldSplitDB.minimapAngle) == "number" and b.scripts.OnUpdate == nil, "drag stores an angle and stops following", GoldSplitDB.minimapAngle)
slash("minimap"); check(b.shown == false and GoldSplitDB.opt.minimapButton == false, "/gsplit minimap hides it")
slash("minimap"); check(b.shown == true and frame("GoldSplitMinimapButton") == b, "and shows the same button again")
-- earned at each boss kill
enter(); advance(10)
MONEY = MONEY + 500; fire("PLAYER_MONEY")
kill("A", 1)
MONEY = MONEY + 1500; fire("PLAYER_MONEY")
kill("B", 2)
MONEY = MONEY + 300; fire("PLAYER_MONEY")
local r = me().runs[#me().runs]
check(r.earnedAt and r.earnedAt.A == 500, "earned at boss A is what was made before it died", r.earnedAt and r.earnedAt.A)
check(r.earnedAt and r.earnedAt.B == 2000, "earned at boss B adds what came after A", r.earnedAt and r.earnedAt.B)
check((r.value or 0) + (r.coin or 0) == 2300, "run total keeps counting after the last boss", (r.value or 0) + (r.coin or 0))
check(GoldSplitDB.lastError == nil, "no error recorded", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
print(string.format("1.1.6 minimap and earned-at: %d passed, %d failed", PASS, FAIL))
