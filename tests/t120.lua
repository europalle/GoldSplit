dofile("t100_common.lua")
-- A bag the test controls: item id -> count, all in bag 0.
BAG = { [8170] = 20, [13444] = 10, [13452] = 4, [274387] = 1000, [4306] = 40 }
local function slots() local t = {}; for id, n in pairs(BAG) do if n > 0 then t[#t + 1] = { itemID = id, stackCount = n } end end; table.sort(t, function(a, b) return a.itemID < b.itemID end); return t end
C_Container = { GetContainerNumSlots = function(b) return b == 0 and (BAGS_GONE and 0 or 16) or 0 end,
  GetContainerItemInfo = function(b, s) if b == 0 then return slots()[s] end end }
ITEMS[13444] = { "Major Mana Potion", 1, 49, 1500, 0 }
ITEMS[13452] = { "Elixir of the Mongoose", 1, 46, 1250, 0 }
ITEMS[274387] = { "Swiftfeather Arrow", 1, 60, 5, 0 }
ITEMS[4306] = { "Silk Cloth", 1, 30, 150, 0 }
CLASS = { [13444] = 0, [13452] = 0, [274387] = 6, [8170] = 7, [4306] = 7 }
C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 134400, CLASS[id] or 15, 0 end
local PRICE = { [8170] = 1400, [7067] = 7500, [11111] = 99999, [13444] = 20000, [13452] = 30000, [274387] = 100 }
TSM_API = { GetCustomPriceValue = function(src, is) return PRICE[tonumber(is:match("%d+"))] end }
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
local function bags() fire("BAG_UPDATE_DELAYED"); advance(3) end
local function windowText() local t = {}; for _, fs in ipairs(frame("GoldSplitFrame").fs) do t[#t + 1] = strip(fs.text) end; return table.concat(t, "|") end

-- off until switched on
enter(); advance(2)
check(not windowText():find("TGPH:"), "the TGPH row is off by default", windowText():sub(1, 200))
check(windowText():find("GPH:"), "the GPH row is still there")
me().opt = nil
GoldSplitDB.opt.rows.tgph = true

-- a potion drunk in a run
fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:7067::::|h[Elemental Earth]|h|rx4."); advance(1)
BAG[13444] = 9; bags()
local r = me().runs[#me().runs]
check(r.consumes == 20000 and r.used[13444] == 1, "one mana potion drunk: 2g against the run", r.consumes)
check(me().session.consumes == 20000, "and against the session", me().session.consumes)
-- an elixir and a volley of arrows
BAG[13452] = 3; BAG[274387] = 950; bags()
check(r.consumes == 20000 + 30000 + 50 * 100 and r.used[274387] == 50, "elixir and 50 arrows added at their market price", r.consumes)
-- things that are not consumables do not count
BAG[4306] = 30; BAG[8170] = 0; bags()
check(r.consumes == 55000, "cloth and leather leaving the bags is not a consume", r.consumes)
-- loot going up never counts
BAG[13444] = 12; bags()
check(r.consumes == 55000, "looting potions costs nothing", r.consumes)
-- the row: session value 4 x 75s = 3g, minus 5g 50s of consumes
advance(600)
local w = windowText()
check(w:find("GPH:|") and w:find("TGPH:|"), "the window shows GPH and TGPH", w:sub(1, 300))
local s = me().session
local total = (s.coin or 0) + (s.value or 0)
check(total == 30000 and s.consumes == 55000, "session: 3g looted, 5g 50s used", total .. " " .. s.consumes)
local gph, tgph = w:match("|GPH:|([^|]*)|"), w:match("TGPH:|([^|]*)|")
check(gph and tgph and gph ~= tgph and tgph:find("-"), "TGPH is lower than GPH, and negative when consumes beat the loot", tostring(gph) .. " vs " .. tostring(tgph))

-- bags that cannot be read (a loading screen) are not a cost
BAGS_GONE = true; bags(); BAGS_GONE = nil; bags()
check(r.consumes == 55000, "an unreadable bag scan counts nothing", r.consumes)

-- selling, mailing, banking, trading potions away is not using them
kill("A", 1); advance(5); leave(); advance(5)
local before = me().session.consumes
fire("MERCHANT_SHOW"); BAG[13444] = 2; bags(); fire("MERCHANT_CLOSED"); bags()
check(me().session.consumes == before, "potions sold to a vendor are not consumes", me().session.consumes - before)
advance(10); fire("MAIL_SHOW"); BAG[13452] = 0; bags(); fire("MAIL_CLOSED"); bags()
check(me().session.consumes == before, "an elixir mailed away is not a consume", me().session.consumes - before)
advance(10); fire("BANKFRAME_OPENED"); BAG[274387] = 200; bags(); fire("BANKFRAME_CLOSED"); bags()
check(me().session.consumes == before, "arrows put in the bank are not consumes", me().session.consumes - before)
advance(10); fire("TRADE_SHOW"); BAG[13444] = 1; bags(); fire("TRADE_CLOSED"); bags()
check(me().session.consumes == before, "a potion traded away is not a consume", me().session.consumes - before)

-- rebuffing between two runs belongs to the farm
advance(10); BAG[13444] = 0; bags()
check(me().session.consumes == before + 20000, "a potion drunk at the door between runs counts for the session", me().session.consumes - before)
check((me().farms.Maraudon.consumes or 0) >= 55000 + 20000, "the farm record keeps its consumes", me().farms.Maraudon.consumes)

-- open world stopwatch
slash("reset")
advance(3600)
local start; for _, fr in ipairs(FRAMES) do if fr.Label and strip(fr.Label.text) == "Start" and fr.kind == "Button" then start = fr end end
start.scripts.OnClick(start, "LeftButton"); advance(60)
BAG[274387] = 100; bags()
check(me().world.consumes == 100 * 100, "arrows shot in the open world count against the stopwatch", me().world.consumes)
check(windowText():find("TGPH:|"), "and the open-world view has the row")

-- logging in again does not bill you for what changed while away
BAG[13444] = 5; BAG[274387] = 5000
relog(PNAME, PSUR, PCLASS)
local wc = me().world.consumes
BAG[274387] = 4990; bags()
check(me().world.consumes == wc or me().world.consumes == wc + 1000, "after a login only what is used from then on counts", (me().world.consumes or 0) - wc)

-- setup has the switch
slash("options")
local found; for _, fr in ipairs(FRAMES) do for _, fs in ipairs(fr.fs or {}) do if strip(fs.text) == "TGPH (after consumes)" then found = true end end end
check(found, "setup lists TGPH under the rows of the main window")
check(GoldSplitDB.lastError == nil, "no internal error", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
done("1.2.0 TGPH: gold per hour after consumes")
