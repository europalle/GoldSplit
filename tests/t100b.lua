dofile("t100_common.lua")
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
slash("speedrun on")
local opt = GoldSplitDB.opt

-- preview before any run exists: a made-up run, window appears in town
slash("preview")
local sp = frame("GoldSplitSplitsFrame")
check(sp and sp.shown, "preview shows the window outside a dungeon")
check(sp and strip(sp.Sub.text):find("preview"), "preview is labelled", sp and strip(sp.Sub.text))
check(GoldSplitDB.splitsWindow and GoldSplitDB.splitsWindow.corner, "window pinned by its top-left corner")
slash("preview")
check(sp.shown == false, "preview off hides it again")

-- a real route with long boss names
enter(); advance(100); kill("Tinkerer Gizlock", 1); advance(200); kill("Princess Theradras the Unyielding", 2); advance(10); leave()
check(sp.shown, "finished run stays on screen")
check(sp.width and sp.width > 300, "auto width fits a long boss name", sp.width)
local autoW = sp.width
check(sp.rows[1].name.w == autoW - 104, "name column uses the room", sp.rows[1].name.w)
-- a width set by hand wins
opt.splitsWidth = 250; advance(1)
check(sp.width == 250, "manual width wins", sp.width)
opt.splitsWidth = nil; advance(1)
check(sp.width == autoW, "auto width again after reset", sp.width)
-- scale of its own
opt.splitsScale = 1.3; advance(1)
check(sp.scale == 1.3, "splits window has its own scale", sp.scale)
check(frame("GoldSplitFrame").scale == 1, "main window scale untouched", frame("GoldSplitFrame").scale)
opt.splitsScale = nil
-- run gold row
local labels = {}
for i = 1, 5 do labels[#labels + 1] = strip(sp.info[i].label.text) end
check(labels[5] == "Run Gold", "run gold row", table.concat(labels, ","))
opt.srGold = false; advance(1)
check(strip(sp.info[5].label.text) == "", "run gold row can be switched off")
opt.srGold = nil

-- preview with real data: half the bosses done, the rest pending, timer running
advance(1000)
slash("preview")
check(sp.shown and rows(sp):find("Tinkerer Gizlock") and rows(sp):find("Princess"), "preview uses the player's own run", rows(sp))
check(sp.timing.on == true, "preview timer runs")
check(#me().runs == 1 and me().records.Maraudon.runs == 1, "preview records nothing")
-- a real run starts: preview ends
enter()
advance(2)
check(strip(sp.Sub.text):find("preview") == nil, "a real run ends the preview", strip(sp.Sub.text))
leave()

-- right-click menu
sp.scripts.OnMouseUp(sp, "RightButton")
local menu = frame("GoldSplitMenu")
check(menu and menu.shown, "right-click opens the menu")
local texts = {}
for _, b in ipairs(menu.buttons) do texts[#texts + 1] = strip(b.Label.text) end
check(texts[1] == "Speedrun view: on" and texts[3] == "Lock position: off", "menu shows current settings", table.concat(texts, " / "))
menu.buttons[3].scripts.OnClick(menu.buttons[3], "LeftButton")
check(opt.splitsLocked == true and menu.shown == false, "menu item toggles the lock and closes the menu")
sp.scripts.OnMouseUp(sp, "RightButton")
check(strip(menu.buttons[3].Label.text) == "Lock position: on", "menu text follows the setting")
-- closes by itself when the mouse is away
for i = 1, 3 do menu.scripts.OnUpdate(menu, 0.5) end
check(menu.shown == false, "menu closes when the mouse leaves")
sp.scripts.OnMouseUp(sp, "RightButton")
MOUSEOVER = menu
for i = 1, 5 do menu.scripts.OnUpdate(menu, 0.5) end
check(menu.shown == true, "menu stays while the mouse is on it")
MOUSEOVER = nil
menu.buttons[6].scripts.OnClick(menu.buttons[6], "LeftButton")
check(opt.splitsShown == false and sp.shown == false, "menu can hide the window")
slash("splits")
check(opt.splitsShown == true, "/gsplit splits brings it back")
-- left click does nothing
sp.scripts.OnMouseUp(sp, "LeftButton")
-- locked: no drag
local moved = false
sp.StartMoving = function() moved = true end
sp.scripts.OnDragStart(sp)
check(moved == false, "locked splits window does not move")
opt.splitsLocked = false
sp.scripts.OnDragStart(sp); sp.scripts.OnDragStop(sp)
check(moved == true and GoldSplitDB.splitsWindow.corner and GoldSplitDB.splitsWindow.x == 100, "drag re-pins the corner", GoldSplitDB.splitsWindow.x)
-- the main window lock is separate
check(opt.locked ~= true, "main window lock untouched")

-- another real run, so there is something on screen again
enter(); advance(90); kill("Tinkerer Gizlock", 1); advance(190); kill("Princess Theradras the Unyielding", 2); advance(5); leave()
check(sp.shown, "window back with a finished run")

-- a client without GetLeft: falls back to the old way without errors
NOLEFT = true
GoldSplitDB.splitsWindow = nil
sp.pinned = nil
advance(2)
check(GoldSplitDB.splitsWindow and GoldSplitDB.splitsWindow.corner == nil, "fallback position saved without the corner")
NOLEFT = nil

-- compact view still works
slash("speedrun off"); advance(1)
check(strip(sp.Foot.text):find("NEW PB 5:20"), "compact footer shows the new best", strip(sp.Foot.text))
done("B splits window")
