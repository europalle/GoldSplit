dofile("t100_common.lua")
-- Bags the test controls: a list of slots in bag 0, each { id, count } or false for empty.
SLOTS = {}
SOLD = {}
BUSY = 0
local function wait(n) for i = 1, n do advance(1) end end
local function put(id, count) SLOTS[#SLOTS + 1] = { id, count } end
C_Container = {
  GetContainerNumSlots = function(b) return b == 0 and (BAGS_GONE and 0 or 32) or 0 end,
  GetContainerItemInfo = function(b, s) local e = b == 0 and SLOTS[s]; if e then return { itemID = e[1], stackCount = e[2], isLocked = e.locked } end end,
  UseContainerItem = function(b, s)
    if not MERCHANT then USED_OUTSIDE = true return end
    if STUCK and SLOTS[s] and SLOTS[s][1] == STUCK then return end
    local e = SLOTS[s]
    if not e then return end
    if SLOW then
      -- as the game does it: a sale takes a moment, and a second one meanwhile is refused
      if PENDING then BUSY = BUSY + 1 return end
      PENDING = s; e.locked = true
      C_Timer.After(0.05, function() SOLD[#SOLD + 1] = { e[1], e[2] }; SLOTS[s] = false; PENDING = nil end)
      return
    end
    SOLD[#SOLD + 1] = { e[1], e[2] }; SLOTS[s] = false
  end,
}
ITEMS[4000] = { "Broken Fang", 0, 20, 120, 0 }           -- grey
ITEMS[4001] = { "Sandfury Claymore", 3, 46, 21000, 1 }   -- blue, binds on pickup
ITEMS[4002] = { "Green Cloak of the Owl", 2, 44, 6000, 2 } -- green, binds on equip, no auction price
ITEMS[4003] = { "Mageweave Cloth", 1, 40, 250, 0 }       -- white, the auction house pays more
ITEMS[4004] = { "Superior Healing Potion", 1, 45, 250, 0 }
ITEMS[4005] = { "Epic Sword", 4, 50, 90000, 1 }
ITEMS[4006] = { "Quest Thing", 1, 40, 0, 1 }
CLASS = { [4004] = 0 }
C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 134400, CLASS[id] or 15, 0 end
local PRICE = { [4003] = 900, [8170] = 1400, [4000] = 50 }
TSM_API = { GetCustomPriceValue = function(src, is) return PRICE[tonumber(is:match("%d+"))] end }
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
local opt = GoldSplitDB.opt
local function loot(id, n) fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:" .. id .. "::::|h[x]|h|rx" .. n .. "."); advance(1) end
local function vendor() MERCHANT = true; fire("MERCHANT_SHOW"); advance(1) end
local function away() MERCHANT = false; fire("MERCHANT_CLOSED"); advance(1) end
local function win() return frame("GoldSplitSellFrame") end
local function open() return win() and win().shown end
local function btn(text) local hit; for _, fr in ipairs(FRAMES) do if fr.plain == text then hit = fr end end; return hit end
local function click(text) local b = btn(text); assert(b, "no control called " .. text); b.scripts.OnClick(b, "LeftButton") end
local function text() local t = {}; for _, fr in ipairs(FRAMES) do if fr == win() or fr.parent == win() then if fr.shown ~= false then for _, fs in ipairs(fr.fs or {}) do t[#t + 1] = strip(fs.text) end end end end; return table.concat(t, "|") end
local function sold(id) local n = 0; for _, s in ipairs(SOLD) do if s[1] == id then n = n + s[2] end end; return n end

-- 1. nothing looted in a run: a vendor visit offers nothing, and bag items are left alone
put(8170, 20); put(4000, 3)
vendor()
check(not open(), "no dungeon loot: no window at the vendor")
away()

-- 2. a run's loot
enter(); advance(2)
loot(4000, 5); loot(4001, 1); loot(4002, 1); loot(4003, 20); loot(4004, 2); loot(4005, 1); loot(4006, 1)
put(4000, 5); put(4001, 1); put(4002, 1); put(4003, 20); put(4004, 2); put(4005, 1); put(4006, 1)
kill("A", 1); advance(5); leave(); advance(5)
check(me().unsold[4000] == 5 and me().unsold[4001] == 1, "loot from a tracked run is remembered", tostring(me().unsold[4000]))
vendor()
local t = text()
check(open(), "at a vendor the window opens")
check(#SOLD == 0, "and nothing is sold by opening it")
-- greys 5 x 1s20c = 6s, the blue 2g 10s, the green 60s: 2g 76s. The old 3 greys make a stack of 3 <= 5 too.
check(t:find("Sandfury Claymore") and t:find("Broken Fang") and t:find("Green Cloak of the Owl"), "it lists the grey, the soulbound blue and the green with no auction price", t:sub(1, 400))
check(not t:find("Mageweave"), "cloth the auction house pays more for is kept")
check(not t:find("Healing Potion"), "potions are never offered")
check(not t:find("Epic Sword"), "an epic is above the blue limit")
check(not t:find("Quest Thing") and not t:find("Rugged Leather"), "no vendor price, or not from a run: not offered")
check(t:find("Sell 7 items for 2g 76s"), "the headline counts 7 items for 2g 76s", t:sub(1, 120))
local first = win().rows[1]
check(strip(first.Name.text):find("Sandfury Claymore"), "the best item is on top", strip(first.Name.text))

-- 3. Not now
click("Not now")
check(not open() and #SOLD == 0, "Not now closes it and sells nothing")
away(); vendor()
check(open(), "it asks again at the next vendor")

-- 4. keep an item
first = win().rows[1]
first.scripts.OnClick(first)
check(GoldSplitDB.sellKeep[4001] == true and text():find("Sell 6 items for 66s"), "clicking the blue keeps it: 6 items for 66s", text():sub(1, 120))
check(strip(first.Price.text) == "kept", "and its row says kept")
first.scripts.OnClick(first)
check(GoldSplitDB.sellKeep[4001] == nil and text():find("Sell 7 items"), "clicking again puts it back")
first.scripts.OnClick(first)

-- 5. Sell
CHAT = {}
click("Sell")
wait(6)
check(sold(4000) == 5 and sold(4002) == 1, "Sell sells the greys and the green", sold(4000) .. " " .. sold(4002))
check(sold(4001) == 0, "the kept blue stays")
check(sold(4003) == 0 and sold(4004) == 0 and sold(4005) == 0 and sold(8170) == 0, "nothing that was not listed is touched")
check(chatHas("Sold 6 items for 66s"), "chat says what was sold", CHAT[1])
check(me().unsold[4000] == nil and me().unsold[4002] == nil and me().unsold[4001] == 1, "sold loot is forgotten, kept loot is not")
check(not USED_OUTSIDE, "nothing is used while no vendor is open")
away(); vendor()
check(not open(), "only a kept item left: no window")
slash("sell")
check(open() and text():find("Nothing to sell") and text():find("Sandfury Claymore"), "/gsplit sell still shows it, so it can be un-kept", text():sub(1, 200))
away()
CHAT = {}; slash("sell")
check(chatHas("Open a vendor first"), "/gsplit sell away from a vendor says so")

-- 6. a stack bigger than the runs gave is left alone
GoldSplitDB.sellKeep = nil
SLOTS = {}; SOLD = {}
enter(); advance(2); loot(4000, 4); kill("A", 1); advance(5); leave(); advance(5)
put(4000, 10); put(4001, 1)
vendor()
check(open() and not text():find("Broken Fang") and text():find("Sell 1 item for 2g 10s"), "a stack of 10 with 4 from runs is not offered", text():sub(1, 160))
away()

-- 7. the quality limit and the auction house switch
SLOTS = {}; put(4001, 1); put(4003, 20); put(4005, 1); put(4002, 1)
me().unsold = { [4001] = 1, [4003] = 20, [4005] = 1, [4002] = 1 }
opt.sellMax = 1
vendor()
check(not open(), "limit white: the blue and the green are not offered, the cloth is worth more at auction")
away()
opt.sellKeepAH = false
vendor()
check(open() and text():find("Mageweave") and not text():find("Claymore"), "auction switch off: the white cloth is offered", text():sub(1, 200))
away()
opt.sellMax = 4; opt.sellKeepAH = nil
vendor()
check(text():find("Epic Sword") and text():find("Claymore"), "limit purple: the epic is offered")
away()
opt.sellMax = nil

-- 8. no price addon: tradable greens are kept, soulbound and grey items are not
TSM_API = nil
advance(200)
SLOTS = {}; put(4001, 1); put(4002, 1); put(4000, 2)
me().unsold = { [4001] = 1, [4002] = 1, [4000] = 2 }
vendor()
check(open() and text():find("Claymore") and text():find("Broken Fang") and not text():find("Green Cloak"), "without a price addon a tradable green is kept", text():sub(1, 200))
away()
TSM_API = { GetCustomPriceValue = function(src, is) return PRICE[tonumber(is:match("%d+"))] end }
advance(200)

-- 9. switched off: no window, /gsplit sell still works
opt.sell = false
vendor()
check(not open(), "switched off: no window by itself")
slash("sell")
check(open(), "but /gsplit sell opens it")
away()
opt.sell = nil

-- 10. loot that left the bags another way is forgotten
SLOTS = {}; put(4000, 2)
me().unsold = { [4001] = 1, [4000] = 2 }
vendor()
check(me().unsold[4001] == nil and me().unsold[4000] == 2, "an item no longer in the bags is forgotten")
away()
BAGS_GONE = true; me().unsold = { [4000] = 2 }
vendor()
check(not open() and me().unsold[4000] == 2, "unreadable bags: nothing offered and nothing forgotten")
away(); BAGS_GONE = nil

-- 11. an item the game refuses to sell is reported, not counted
SLOTS = {}; SOLD = {}; put(4000, 2); put(4001, 1)
me().unsold = { [4000] = 2, [4001] = 1 }
STUCK = 4001
vendor(); CHAT = {}
click("Sell"); wait(10)
check(chatHas("Sold 2 items for 2s 40c") and chatHas("1 item was not sold"), "what did not leave the bags is said so", table.concat(CHAT, " / "))
check(me().unsold[4001] == 1, "and it stays on the list")
STUCK = nil; away()

-- 12. the vendor window closing in the middle stops it
SLOTS = {}; SOLD = {}
for i = 1, 20 do put(4000, 1) end
me().unsold = { [4000] = 20 }
vendor(); CHAT = {}
click("Sell")
check(#SOLD == 1, "one item is sold on the click, not a handful", #SOLD)
wait(2)
check(#SOLD == 3, "then one after the other", #SOLD)
away(); wait(3)
check(#SOLD == 3 and chatHas("Sold 3 items") and chatHas("17 items were not sold: the vendor window closed"), "closing the vendor stops the rest", table.concat(CHAT, " / "))
check(not USED_OUTSIDE, "and nothing is used after it closed")

-- 13. more than ten different items: the rest is summed up
SLOTS = {}; SOLD = {}; me().unsold = {}
for i = 1, 13 do ITEMS[5000 + i] = { "Junk " .. i, 0, 10, 100 + i, 0 }; put(5000 + i, 1); me().unsold[5000 + i] = 1 end
vendor()
check(text():find("Sell 13 items") and text():find("and 3 more, worth"), "thirteen items: ten rows and a line for the other three", text():sub(1, 160))
click("Sell"); wait(20)
check(#SOLD == 13, "all thirteen are sold, also the ones not shown", #SOLD)
away()

-- 13b. Seen in the game on 21 Dec: selling several at once got "That object is busy" and
-- only part of the loot was sold. A sale takes a moment and the game refuses a second one
-- meanwhile. Every item must still be sold, and the game must never have to refuse.
SLOTS = {}; SOLD = {}; me().unsold = {}; BUSY = 0; SLOW = true
for i = 1, 13 do put(5000 + i, 1); me().unsold[5000 + i] = 1 end
vendor(); CHAT = {}
click("Sell"); wait(40)
check(#SOLD == 13 and BUSY == 0, "a slow vendor: all thirteen sold, and the game never said busy", #SOLD .. " sold, " .. BUSY .. " refused")
check(chatHas("Sold 13 items") and not chatHas("not sold"), "and the chat line counts them all", table.concat(CHAT, " / "))
SLOW = nil
away()

-- 14. loot from Lost Item mail and a first login with this version
me().unsold = nil
me().runs[#me().runs].loot = { [4000] = 3 }
me().runs[#me().runs].t0 = GetServerTime() - 3600
me().runs[1].loot = { [4001] = 1 }
me().runs[1].t0 = GetServerTime() - 3 * 86400
relog(PNAME, PSUR, PCLASS)
check(me().unsold and me().unsold[4000] == 3 and me().unsold[4001] == nil, "first login with this version: loot of the last twelve hours is taken along, older loot is not")

-- 15. the settings tab
slash("options")
local found = {}
for _, fr in ipairs(FRAMES) do for _, fs in ipairs(fr.fs or {}) do found[strip(fs.text)] = true end end
check(found["Offer to sell my dungeon loot when I open a vendor"] and found["Keep what the auction house pays more for"] and found["Sell items up to: Rare (blue)"], "the Selling tab has the switch, the limit and the auction house tick box")
check(GoldSplitDB.lastError == nil, "no internal error", GoldSplitDB.lastError and (tostring(GoldSplitDB.lastError.where) .. ": " .. tostring(GoldSplitDB.lastError.err)))
done("1.3.0 selling dungeon loot")
