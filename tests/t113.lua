dofile("t100_common.lua")
load_addon()
local opt = GoldSplitDB.opt
local main = frame("GoldSplitFrame")
check(main ~= nil and GoldSplitDB.lastError == nil, "main window builds with no image files", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
local src = io.open("../GoldSplit.lua"):read("*a")
check(not src:lower():find("addons\\\\goldsplit", 1, true) and not src:find("MoneyLooter", 1, true), "no addon texture path and no borrowed-asset note left in the code")
-- the plus / minus toggle
local toggle, closes = nil, {}
for _, fr in ipairs(FRAMES) do
  if fr.Upright then toggle = fr end
  if fr.kind == "Button" and fr.fs and fr.fs[1] and strip(fr.fs[1].text) == "X" then closes[#closes + 1] = fr end
end
check(toggle ~= nil and toggle.Upright.shown == true, "details toggle shows a plus while closed")
toggle.scripts.OnClick(toggle)
check(opt.details == true and toggle.Upright.shown == false, "click opens the details and shows a minus")
toggle.scripts.OnClick(toggle)
check(opt.details == false and toggle.Upright.shown == true, "click again closes them")
-- setup's tick box keeps the toggle in step
slash("options")
local box; for _, fr in ipairs(FRAMES) do if fr.fs and fr.fs[1] and strip(fr.fs[1].text) == "Session details rows" then box = fr end end
box.checked = true; box.scripts.OnClick(box)
check(opt.details == true and toggle.Upright.shown == false, "setup tick box and the toggle stay in step")
-- close buttons: main window and setup window
closes = {}
for _, fr in ipairs(FRAMES) do if fr.kind == "Button" and fr.fs and fr.fs[1] and strip(fr.fs[1].text) == "X" then closes[#closes + 1] = fr end end
check(#closes == 2, "two close buttons: main window and setup window", #closes)
local setup = frame("GoldSplitSetupFrame")
for _, c in ipairs(closes) do c.scripts.OnClick(c) end
check(main.shown == false and opt.shown == false and setup.shown == false, "both close buttons work")
done("1.1.3 own buttons")
