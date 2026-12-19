dofile("t100_common.lua")
ITEMS[274651] = { "Zealot Plate", 3, 50, 17834, 1 }     -- soulbound: vendor value
ITEMS[3964] = { "Thick Cloak", 0, 40, 2127, 0 }
ITEMS[4338] = { "Mageweave Cloth", 1, 40, 250, 0 }
ITEMS[9478] = { "Ripsaw", 3, 48, 28042, 1 }
ITEMS[14047] = { "Runecloth", 1, 50, 400, 0 }
TSM_API = { GetCustomPriceValue = function(src, is) return ({ [4338] = 489, [14047] = 900, [7067] = 7500 })[tonumber(is:match("%d+"))] end }
MAILS = {}
function GetInboxNumItems() return #MAILS, MAILTOTAL or #MAILS end
function GetInboxHeaderInfo(i) local m = MAILS[i]; if not m then return end return nil, nil, m.sender, m.subject, 0, 0, 29, #m.items, false, false end
function GetInboxItem(i, j) local it = MAILS[i] and MAILS[i].items[j]; if it then return ITEMS[it[1]][1], it[1], 134400, it[2], 1, true end end
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
GoldSplitDB.opt.export = true
local function windowText() local t = {}; for _, fs in ipairs(frame("GoldSplitFrame").fs) do t[#t + 1] = strip(fs.text) end; return table.concat(t, "|") end
local function hits() local n, tipText = 0, nil; for _, r in ipairs(FRAMES) do if r.warn then n = n + 1; tipText = r.warn[2] end end; return n, tipText end
local function loot(id, n) fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:" .. id .. "::::|h[" .. ITEMS[id][1] .. "]|h|r" .. (n and ("x" .. n .. ".") or ".")) end

-- 1. bosses that are looted: no warning
enter(); advance(30)
kill("A", 1); fire("LOOT_OPENED"); loot(7067, 1); advance(20)
kill("B", 2); fire("LOOT_OPENED"); loot(7067, 1); advance(20)
leave(); advance(5)
check(me().unlooted == nil, "looted bosses leave nothing waiting", me().unlooted and me().unlooted.n)
check(not windowText():find("AlertNew"), "and no warning sign")
HOOKS = nil; fire("CHAT_MSG_SYSTEM", "Maraudon has been reset."); advance(6)

-- 2. bosses killed and walked away from
enter(); advance(30)
kill("A", 1); advance(40)
check((me().unlooted and me().unlooted.n or 0) == 0, "one kill: not judged until the next kill or the way out")
kill("B", 2); advance(40)
check(me().unlooted and me().unlooted.n == 1 and me().unlooted.farm == "Maraudon", "the first boss was left unlooted", me().unlooted and me().unlooted.n)
leave(); advance(5)
check(me().unlooted.n == 2 and me().runs[#me().runs].unlooted == 2, "leaving settles the last one: two waiting", me().unlooted.n)
local w = windowText()
check(w:find("GPH:||TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew", 1, true), "the GPH number carries the warning sign", w:sub(1, 300))
local n, tipText = hits()
check(n >= 1 and tipText:find("2 bosses were not looted") and tipText:find("Lost Item") and tipText:find("take it out of the mailbox"), "its tooltip says why and when it clears", tostring(tipText))
local value0 = me().farms.Maraudon.value

-- 3. the mailbox: looking is not collecting
MAILS = {
  { sender = "Steamwheedle Lost and Found", subject = "Lost Item", items = { { 274651, 1 }, { 3964, 1 }, { 4338, 2 }, { 9478, 1 } } },
  { sender = "Somefriend", subject = "cloth for you", items = { { 14047, 20 } } },
}
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); advance(5)
check(me().farms.Maraudon.value == value0 and me().unlooted.n == 2, "opening the mailbox counts nothing")
-- a friend's cloth taken, with the game's "You receive item" line: not loot, not Lost and Found
MAILS[2].items = {}
fire("CHAT_MSG_LOOT", "You receive item: |cffffffff|Hitem:14047::::|h[Runecloth]|h|rx20.")
fire("MAIL_INBOX_UPDATE"); advance(5)
check(me().farms.Maraudon.value == value0, "a friend's mail is not counted", me().farms.Maraudon.value - value0)
-- TSM (or you) takes two of the lost items
CHAT = {}
MAILS[1].items = { { 4338, 2 }, { 9478, 1 } }
fire("MAIL_INBOX_UPDATE"); advance(1)
check(me().farms.Maraudon.value == value0 + 17834 + 2127, "the plate and the cloak are counted for the farm at their value", me().farms.Maraudon.value - value0)
-- and the rest; the mail is gone
table.remove(MAILS, 1)
fire("MAIL_INBOX_UPDATE"); advance(5)
local total = 17834 + 2127 + 2 * 489 + 28042
check(me().farms.Maraudon.value == value0 + total and me().farms.Maraudon.mailed == total, "all five items counted once: 4g 89c of cloth at auction value, the rest at vendor", me().farms.Maraudon.value - value0)
check(me().farms.Maraudon.items[9478] == 1 and me().farms.Maraudon.items[4338] == 2, "they are in the farm's drop counts")
check(chatHas("Lost and Found: 5 items worth") and chatHas("for Maraudon"), "one chat line says what was counted", CHAT[#CHAT])
check(me().unlooted == nil and not windowText():find("AlertNew") and (hits()) == 0, "the warning is gone once the mail is collected")
local s = me().session
check(s and (s.value or 0) >= total, "the session the bosses belong to gets the loot too, so its GPH catches up", s and s.value)
fire("MAIL_CLOSED")

-- 4. what was taken while GoldSplit was not looking is not counted on the next visit
MAILS = { { sender = "Steamwheedle Lost and Found", subject = "Lost Item", items = { { 9478, 1 } } } }
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); fire("MAIL_CLOSED")
MAILS = {}
local v1 = me().farms.Maraudon.value
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); advance(5)
check(me().farms.Maraudon.value == v1, "each visit starts from what is in the mailbox then", me().farms.Maraudon.value - v1)
-- a Lost Item mail pushed out of view by new mail is not a collection
MAILS = { { sender = "Steamwheedle Lost and Found", subject = "Lost Item", items = { { 9478, 1 } } } }; MAILTOTAL = 50
fire("MAIL_INBOX_UPDATE")
MAILS = {}; MAILTOTAL = 51
fire("MAIL_INBOX_UPDATE"); advance(5)
check(me().farms.Maraudon.value == v1, "a mail that drops out of view when new mail arrives is not counted", me().farms.Maraudon.value - v1)
MAILTOTAL = nil

-- 5. a mailbox the game no longer has open is closed, even if nothing said so
Enum = Enum or {}; Enum.PlayerInteractionType = { MailInfo = 17, Auctioneer = 21, Banker = 8, Merchant = 5 }
C_PlayerInteractionManager = { IsInteractingWithNpcOfType = function(kind) return false end }
fire("MAIL_SHOW")
MONEY = MONEY + 77; fire("PLAYER_MONEY"); advance(1)
local last; for _, e in ipairs(me().events) do if e[2] == "money" then last = e[4] end end
check(last == "loot", "the game says no mailbox is open: coin is loot, not mail", tostring(last))
check(GoldSplitDB.lastError == nil, "no internal error", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
done("1.2.2 loot by mail")
