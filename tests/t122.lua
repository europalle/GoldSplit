dofile("t100_common.lua")
load_addon()
GoldSplitDB.autoTrack.Maraudon = true
GoldSplitDB.opt.export = true   -- keep every event, so the reason filed for each coin change can be read
local function coinRow() return me().runs[#me().runs].coin end
local function reasons() local t = {}; for _, e in ipairs(me().events) do if e[2] == "money" then t[#t + 1] = e[4] end end; return t end

-- The report: the mailbox was opened and the game never said it closed. Coin looted in the
-- next run was filed as mail and left out of the run.
fire("MAIL_SHOW"); advance(5)
enter(); advance(10)
MONEY = MONEY + 1234; fire("PLAYER_MONEY"); advance(1)
local r = reasons()
check(r[#r] == "loot", "coin looted in a dungeon after a mailbox visit is loot, not mail", tostring(r[#r]))
check(coinRow() == 1234, "and it counts for the run", coinRow())
leave(); advance(5)

-- a fight starting closes a window that was left "open"
fire("MAIL_SHOW"); fire("AUCTION_HOUSE_SHOW"); advance(2)
fire("PLAYER_REGEN_DISABLED")
MONEY = MONEY + 50; fire("PLAYER_MONEY"); advance(1)
r = reasons(); check(r[#r] == "loot", "a fight starting ends a stale mailbox or auction window", tostring(r[#r]))

-- the newer "interaction ended" event closes the right one
Enum = Enum or {}; Enum.PlayerInteractionType = { MailInfo = 17, Auctioneer = 21, Banker = 8, TradePartner = 1, Trainer = 7, Merchant = 5 }
fire("MAIL_SHOW"); fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
MONEY = MONEY + 50; fire("PLAYER_MONEY"); advance(1)
r = reasons(); check(r[#r] == "loot", "the interaction-ended event closes the mailbox", tostring(r[#r]))
-- and a mailbox that is really open still counts as one
fire("MAIL_SHOW"); MONEY = MONEY + 999; fire("PLAYER_MONEY"); advance(1)
r = reasons(); check(r[#r] == "mail", "gold taken from an open mailbox is still mail", tostring(r[#r]))
fire("MAIL_CLOSED")
-- a vendor window survives a fight starting (repairs mid-pull are real), but not a loading screen
fire("MERCHANT_SHOW"); fire("PLAYER_REGEN_DISABLED"); MONEY = MONEY - 10; fire("PLAYER_MONEY"); advance(1)
r = reasons(); check(r[#r] == "vendor", "a vendor window is not closed by combat", tostring(r[#r]))
fire("PLAYER_ENTERING_WORLD"); advance(3); MONEY = MONEY + 10; fire("PLAYER_MONEY"); advance(1)
r = reasons(); check(r[#r] == "loot", "a loading screen closes every window", tostring(r[#r]))

-- the mail probe: only Lost Item mails are looked at
local MAILS = {
  { "Steamwheedle Lost and Found", "Lost Item", { { "Zealot Plate", 14990, 1, 2 }, { "Mageweave Cloth", 4338, 2, 1 } }, "You left this behind." },
  { "Somefriend", "hey", { { "Runecloth", 14047, 20, 1 } }, "private words" },
}
function GetInboxNumItems() return #MAILS, #MAILS end
function GetInboxHeaderInfo(i) local m = MAILS[i]; return nil, nil, m[1], m[2], 0, 0, 29.5, #m[3], false, false end
function GetInboxItem(i, j) local it = MAILS[i][3][j]; if it then return it[1], it[2], 134400, it[3], it[4], true end end
function GetInboxItemLink(i, j) local it = MAILS[i][3][j]; return it and ("|Hitem:" .. it[2] .. "|h[" .. it[1] .. "]|h") or nil end
READ = {}
function GetInboxText(i) READ[i] = true; return MAILS[i][4] end
slash("mailprobe")
local p = GoldSplitDB.mailProbe
check(p and p.inbox == 2 and #p.mails == 1 and p.other == 1, "the probe notes the Lost Item mail and only counts the other", p and (#p.mails .. " " .. p.other))
check(p.mails[1].sender == "Steamwheedle Lost and Found" and p.mails[1].subject == "Lost Item" and #p.mails[1].items == 2 and p.mails[1].items[1].id == 14990 and p.mails[1].text == "You left this behind.", "with its sender, subject, attachments and text")
check(READ[2] == nil, "a friend's mail is never opened")
check(chatHas("Mail probe: 2 mails in the inbox, 1 of them Lost Item"), "and says what it found", CHAT[#CHAT])
check(GoldSplitDB.lastError == nil, "no internal error", GoldSplitDB.lastError and GoldSplitDB.lastError.err)
done("1.2.1 stale windows and the mail probe")
