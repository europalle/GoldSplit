-- GoldSplit: gold per hour and speedrun splits for dungeon farming, an open-world loot
-- timer, farms ranked by the player's own numbers, and item cooldown reminders.
-- It never casts, buys or moves anything. Two things happen on a click of yours and
-- never otherwise: Reset resets your instances, Sell sells dungeon loot at a vendor.
-- Data is written to disk by the game on /reload or logout.

local ADDON = ...
local VERSION = "1.3.0"
local MAX_EVENTS = 6000
local MAX_GOLDLOG = 800
local RESUME_WINDOW = 600         -- seconds: a corpse run back inside this window continues the same run
local SALT_SHAKER = 15846
local REFINED_SALT = 15409
local SALT_CD = 71 * 3600

-- Bosses the client may not announce with ENCOUNTER_END. Add more in game with /gsplit boss.
local DEFAULT_BOSSES = {
  [12201] = "Princess Theradras", [12203] = "Landslide", [13596] = "Rotgrip", [13601] = "Tinkerer Gizlock",
  [13282] = "Noxxion", [12258] = "Razorlash", [12236] = "Lord Vyletongue", [12225] = "Celebras the Cursed",
}

local db, me, charKey, opt
local state = { merchant = false, mail = false, ah = false, trainer = false, trade = false, bank = false }
-- Lua allows 200 local variables in one file and this one is close to that. New pieces hang
-- their functions on this table and keep their own locals inside a do ... end block.
local track = {}
local inInstance, lastMoney
local pending = {}

local function now() return (GetServerTime and GetServerTime()) or time() end
local function sessionGap() return ((opt and opt.sessionGap) or 15) * 60 end

local function say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99GoldSplit|r: " .. tostring(msg))
end

local function safe(f, ...)
  if type(f) ~= "function" then return nil end
  local r = { pcall(f, ...) }
  if r[1] then return unpack(r, 2) end
  return nil
end

local function money(c)
  c = math.floor(c or 0)
  local neg = c < 0
  if neg then c = -c end
  local s = string.format("%dg %ds %dc", math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100)
  return neg and ("-" .. s) or s
end

local function dur(s)
  s = math.max(0, math.floor(s or 0))
  if s >= 86400 then return string.format("%dd %dh", math.floor(s / 86400), math.floor(s % 86400 / 3600)) end
  if s >= 3600 then return string.format("%dh %dm", math.floor(s / 3600), math.floor(s % 3600 / 60)) end
  return string.format("%dm %ds", math.floor(s / 60), s % 60)
end

-- Run fn once, a moment later, however many times it was asked for meanwhile.
local function later(key, delay, fn)
  if pending[key] then return end
  pending[key] = true
  C_Timer.After(delay, function()
    pending[key] = nil
    local ok, err = pcall(fn)
    if not ok and db then db.lastError = { t = now(), where = key, err = tostring(err) } end
  end)
end

-- The event log. GoldSplit itself reads two kinds back: "enter" (the instances-an-hour
-- count) and "reset". Everything else is detail for outside tools, kept only when the
-- player has switched the character export on.
local function logEvent(kind, a, b, c, d)
  if not me then return end
  if kind ~= "enter" and kind ~= "reset" and not (opt and opt.export) then return end
  local ev = me.events
  ev[#ev + 1] = { now(), kind, a, b, c, d }
  if #ev > MAX_EVENTS then
    local keep = {}
    for i = #ev - MAX_EVENTS + 1001, #ev do keep[#keep + 1] = ev[i] end
    me.events = keep
  end
end

local function itemInfo(id)
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, link, quality, ilvl, _, _, _, _, _, _, sell, _, _, bind = safe(f, id)
  return name, link, quality, ilvl, sell, bind
end

local function itemCount(id)
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  return safe(f, id) or 0
end

-- Market value of an item: TradeSkillMaster's (dbmarket) when it has one, otherwise
-- Auctionator's last scanned price. nil when neither addon knows the item.
local function marketValue(id)
  if TSM_API and TSM_API.GetCustomPriceValue then
    local v = safe(TSM_API.GetCustomPriceValue, "dbmarket", "i:" .. id)
    if v then return v end
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.GetAuctionPriceByItemID then
    local v = safe(api.GetAuctionPriceByItemID, "GoldSplit", id)
    if type(v) == "number" and v > 0 then return v end
  end
end

-- which addons the prices can come from; nil means vendor prices only
local function priceSource()
  local tsm = TSM_API and TSM_API.GetCustomPriceValue and true
  local atr = Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID and true
  if tsm and atr then return "TradeSkillMaster, then Auctionator" end
  if tsm then return "TradeSkillMaster" end
  if atr then return "Auctionator" end
end

-- What one looted item is worth: vendor price for greys and soulbound items,
-- market value for anything tradable, never less than vendor.
-- Prices are remembered for two minutes: the loot list asks for every item every second.
local valueOf
do
  local cache = {}
  valueOf = function(id)
    local t = (GetTime and GetTime()) or 0
    local c = cache[id]
    if c and (t - c[1]) < 120 then return c[2], c[3], c[4], c[5] end
    local name, link, quality, _, sell, bind = itemInfo(id)
    sell = sell or 0
    local market = marketValue(id)
    local value = sell
    if market and bind ~= 1 and (quality or 1) >= 1 and market > sell then value = market end
    if name then cache[id] = { t, value, sell, market, link or name } end   -- only once the item is known
    return value, sell, market, link or name
  end
end

local function clock(s)
  s = math.floor(s or 0)
  local sign = ""
  if s < 0 then sign = "-"; s = -s end
  if s >= 3600 then return string.format("%s%d:%02d:%02d", sign, math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60) end
  return string.format("%s%d:%02d", sign, math.floor(s / 60), s % 60)
end

local function gold(c)
  c = math.floor(c or 0)
  if math.abs(c) >= 10000 then return string.format("%.1fg", c / 10000) end
  return string.format("%ds", math.floor(c / 100))
end

-- money with coloured g, s, c letters, for the windows and for chat
local function coins(c)
  c = math.floor(c or 0)
  local neg = c < 0 and "-" or ""
  if c < 0 then c = -c end
  local g, s, k = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
  if g > 0 then return string.format("%s%d|cffffd100g|r %02d|cffc7c7cfs|r", neg, g, s) end
  if s > 0 then return string.format("%s%d|cffc7c7cfs|r %02d|cffeda55fc|r", neg, s, k) end
  return string.format("%s%d|cffeda55fc|r", neg, k)
end

-- Run time to a tenth of a second. A run's start is saved in whole server seconds; the
-- client's own clock (GetTime) supplies the fraction. The link between the two is made
-- once per run and then left alone, so the timer does not jump.
local round1, runElapsed, runClockStart
do
  local base = setmetatable({}, { __mode = "k" })
  round1 = function(x) return math.floor(x * 10 + 0.5) / 10 end
  runClockStart = function(r)
    local g = GetTime and GetTime()
    if type(g) == "number" then base[r] = g end
  end
  runElapsed = function(r)
    local whole = now() - r.t0
    local g = GetTime and GetTime()
    if type(g) ~= "number" then return whole end
    local est = g - whole
    local b = base[r]
    if not b or math.abs(b - est) > 1.5 then b = est; base[r] = b end
    return math.max(0, g - b)
  end
end

---------------------------------------------------------------------------
-- Snapshots
---------------------------------------------------------------------------
local function snapMoney(reason)
  local m = GetMoney()
  me.money = m
  me.moneyAt = now()
  if not (opt and opt.export) then return end
  local g = me.goldLog
  if #g == 0 or g[#g][2] ~= m then
    g[#g + 1] = { now(), m, reason }
    if #g > MAX_GOLDLOG then table.remove(g, 1) end
  end
end

local function snapGear()
  if not opt.export then return end
  local gear = {}
  for slot = 1, 19 do
    local link = GetInventoryItemLink("player", slot)
    if link then
      local id = GetInventoryItemID("player", slot)
      local name, _, quality, ilvl = itemInfo(link)
      gear[slot] = { id = id, name = name or link:match("%[(.-)%]"), ilvl = ilvl, q = quality, link = link }
    end
  end
  me.gear = gear
  me.gearAt = now()
end

-- In combat the client can hand addons numbers they may not do math with or store.
local function plainNumber(v)
  if type(v) ~= "number" then return nil end
  local ok, r = pcall(function() return v + 0 end)
  return ok and r or nil
end

local function snapStats()
  if not opt.export then return end
  if safe(InCombatLockdown) then return end   -- read stats between fights only
  local s = {}
  s.level = UnitLevel("player")
  s.health = UnitHealthMax("player")
  s.mana = safe(UnitPowerMax, "player", 0)
  local names = { "str", "agi", "sta", "int", "spi" }
  for i = 1, 5 do
    local _, eff = safe(UnitStat, "player", i)
    s[names[i]] = eff
  end
  local base, pos, neg = safe(UnitRangedAttackPower, "player")
  base, pos, neg = plainNumber(base), plainNumber(pos), plainNumber(neg)
  if base then s.rap = base + (pos or 0) + (neg or 0) end
  base, pos, neg = safe(UnitAttackPower, "player")
  base, pos, neg = plainNumber(base), plainNumber(pos), plainNumber(neg)
  if base then s.ap = base + (pos or 0) + (neg or 0) end
  s.critRanged = safe(GetRangedCritChance)
  s.critMelee = safe(GetCritChance)
  s.hitModifier = safe(GetHitModifier)
  s.hitRangedModifier = safe(GetRangedHitModifier)
  if CR_HIT_RANGED then s.hitRangedRating = safe(GetCombatRatingBonus, CR_HIT_RANGED) end
  if CR_HIT_MELEE then s.hitMeleeRating = safe(GetCombatRatingBonus, CR_HIT_MELEE) end
  s.haste = safe(GetRangedHaste)
  local _, armor = safe(UnitArmor, "player")
  s.armor = armor
  me.stats = s
  me.statsAt = now()
end

local function snapProfessions()
  if not opt.export then return end
  local list = {}
  if GetProfessions and GetProfessionInfo then
    local slots = { GetProfessions() }
    for i = 1, select("#", GetProfessions()) do
      local index = slots[i]
      if index then
        local name, _, rank, maxRank, _, _, line = safe(GetProfessionInfo, index)
        if name then list[#list + 1] = { name = name, rank = rank, max = maxRank, line = line } end
      end
    end
  end
  if #list == 0 and GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      if name and not isHeader then list[#list + 1] = { name = name, rank = rank, max = maxRank } end
    end
  end
  me.professions = list
  me.professionsAt = now()
end

local function scanContainers(first, last, extra)
  local out, slotsUsed, slotsTotal = {}, 0, 0
  local C = C_Container
  local numSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local bags = {}
  if extra then bags[#bags + 1] = extra end
  for b = first, last do bags[#bags + 1] = b end
  for _, bag in ipairs(bags) do
    local n = safe(numSlots, bag) or 0
    slotsTotal = slotsTotal + n
    for slot = 1, n do
      local id, count
      if C and C.GetContainerItemInfo then
        local info = safe(C.GetContainerItemInfo, bag, slot)
        if type(info) == "table" then id, count = info.itemID, info.stackCount end
      elseif GetContainerItemInfo then
        local _, c, _, _, _, _, _, _, _, itemID = safe(GetContainerItemInfo, bag, slot)
        id, count = itemID, c
      end
      if id then
        slotsUsed = slotsUsed + 1
        out[id] = (out[id] or 0) + (count or 1)
      end
    end
  end
  return out, slotsUsed, slotsTotal
end

local function snapBags()
  local items, used, total = scanContainers(0, 5)
  me.bags = { items = items, used = used, total = total, at = now() }
end

local function snapBank()
  local items, used, total = scanContainers(6, 12, -1)
  me.bank = { items = items, used = used, total = total, at = now() }
end

local DIFFICULTY = { [0] = "orange", [1] = "yellow", [2] = "green", [3] = "grey" }
local LEGACY_DIFFICULTY = { optimal = "orange", medium = "yellow", easy = "green", trivial = "grey" }

local function scanRecipes()
  if not opt.export then return end
  local T = C_TradeSkillUI
  local profName, rank, maxRank
  local recipes = {}
  if T and T.GetAllRecipeIDs and T.GetRecipeInfo then
    local info = safe(T.GetChildProfessionInfo) or safe(T.GetBaseProfessionInfo)
    if type(info) == "table" then
      profName = info.parentProfessionName or info.professionName
      rank, maxRank = info.skillLevel, info.maxSkillLevel
    end
    local ids = safe(T.GetAllRecipeIDs) or {}
    for _, id in ipairs(ids) do
      local r = safe(T.GetRecipeInfo, id)
      if type(r) == "table" and r.learned then
        local entry = { id = id, name = r.name, color = DIFFICULTY[r.relativeDifficulty] or r.relativeDifficulty }
        local sch = safe(T.GetRecipeSchematic, id, false)
        if type(sch) == "table" then
          entry.makes = sch.outputItemID
          entry.qty = sch.quantityMin
          local mats = {}
          for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
            local rg = slot.reagents and slot.reagents[1]
            if rg and rg.itemID then mats[#mats + 1] = { rg.itemID, slot.quantityRequired } end
          end
          entry.mats = mats
        end
        local cd = safe(T.GetRecipeCooldown, id)
        if cd and cd > 0 then entry.cdLeft = math.floor(cd) end
        recipes[#recipes + 1] = entry
      end
    end
  end
  if #recipes == 0 and GetNumTradeSkills and GetTradeSkillInfo then
    profName, rank, maxRank = safe(GetTradeSkillLine)
    for i = 1, GetNumTradeSkills() do
      local name, kind = GetTradeSkillInfo(i)
      if name and kind ~= "header" then
        local entry = { name = name, color = LEGACY_DIFFICULTY[kind] or kind }
        local link = safe(GetTradeSkillItemLink, i)
        if link then entry.makes = tonumber(link:match("item:(%d+)")) end
        local mats = {}
        for r = 1, (safe(GetTradeSkillNumReagents, i) or 0) do
          local _, _, need = safe(GetTradeSkillReagentInfo, i, r)
          local rl = safe(GetTradeSkillReagentItemLink, i, r)
          if rl then mats[#mats + 1] = { tonumber(rl:match("item:(%d+)")), need } end
        end
        entry.mats = mats
        recipes[#recipes + 1] = entry
      end
    end
  end
  if profName and #recipes > 0 then
    me.recipes[profName] = { at = now(), rank = rank, max = maxRank, list = recipes }
  end
end

local function scanTrainer()
  if not opt.export or not GetNumTrainerServices then return end
  local list = {}
  for i = 1, GetNumTrainerServices() do
    local name, a, b = safe(GetTrainerServiceInfo, i)
    if name then
      local e = { name = name, info = a, state = b }
      e.cost = safe(GetTrainerServiceCost, i)
      local skill, need = safe(GetTrainerServiceSkillReq, i)
      e.skill, e.need = skill, need
      list[#list + 1] = e
    end
  end
  if #list > 0 then
    me.trainer = { at = now(), npc = UnitName("npc") or UnitName("target"), list = list }
  end
end

---------------------------------------------------------------------------
-- Cooldowns and reminders
---------------------------------------------------------------------------
local GETTIME_WRAP = 2 ^ 32 / 1000

local function itemCooldownLeft(id)
  local f = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
  local start, duration = safe(f, id)
  if type(start) == "number" and type(duration) == "number" and start > 0 and duration > 2 then
    local t = GetTime()
    if start > t + 1 then start = start - GETTIME_WRAP end
    local left = start + duration - t
    if left > 0 and left < 30 * 86400 then return left end
  end
  return nil
end

local function readCooldowns()
  for id, name in pairs(db.tracked) do
    if itemCount(id) > 0 then
      local left = itemCooldownLeft(id)
      if left then
        local ready = now() + math.floor(left)
        local cd = me.cooldowns[id]
        if not cd or math.abs((cd.readyAt or 0) - ready) > 120 then
          local fresh = not cd or (cd.readyAt or 0) <= now()
          me.cooldowns[id] = { name = name, readyAt = ready, seen = now(), source = "item" }
          if fresh then say(name .. " used. I will remind you in " .. dur(left) .. ".") end
        end
      end
    end
  end
end

local function announce(msg)
  say(msg)
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
    pcall(RaidNotice_AddMessage, RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
  end
  if PlaySound and (not opt or opt.sound ~= false) then
    pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master")
  end
end

local function checkReminders(loginSummary)
  local t = now()
  for key, c in pairs(db.chars) do
    for id, cd in pairs(c.cooldowns or {}) do
      local left = (cd.readyAt or 0) - t
      if left <= 0 then
        if not cd.notified or loginSummary then
          cd.notified = t
          announce(string.format("%s is READY on %s.", cd.name or ("item " .. id), key))
        end
      elseif loginSummary then
        say(string.format("%s on %s: ready in %s.", cd.name or ("item " .. id), key, dur(left)))
      end
    end
  end
end

---------------------------------------------------------------------------
-- Dungeon runs, farm sessions, records, open-world tracker
---------------------------------------------------------------------------
local cleu = CreateFrame("Frame")
local ui = {}
-- A row under the speedrun timer is shown unless it was switched off: prev, bpt, sob, pb.
function track.info(key) return not (opt and opt.srInfo and opt.srInfo[key] == false) end
-- The first-time setup window is open: both windows then show a sample, whatever is hidden.
function track.setupOpen() return (ui.wizard and ui.wizard:IsShown()) and true or false end
local merchantSince

local function openRun()
  local r = me.runs[#me.runs]
  if r and not r.t1 then return r end
end

-- the run being recorded: nil when there is none, or when you answered "No" to tracking it
local function currentRun()
  local r = openRun()
  if r and not r.skip then return r end
end

local function copySession(s)
  if not s then return nil end
  local c = {}
  for k, v in pairs(s) do c[k] = v end
  c.items = {}
  for k, v in pairs(s.items or {}) do c.items[k] = v end
  return c
end

local sessionBeforeRun

local function recordsFor(inst)
  me.records[inst] = me.records[inst] or { runs = 0, value = 0, time = 0, best = {}, splits = {} }
  return me.records[inst]
end

---------------------------------------------------------------------------
-- Farms: one running total per place (a dungeon, or the zone where the open-world
-- stopwatch was started), so places can be compared on the player's own numbers.
---------------------------------------------------------------------------
local SKINNING_IDS = { [8613] = true, [8617] = true, [8618] = true, [10768] = true, [32678] = true }
local lastSkinAt = 0
local pull             -- { name =, t0 = } while a boss encounter is running
local merchantRepair   -- repair bill when the merchant window opened

local function specTag()
  -- Forever uses the modern specialization API; the Classic talent-tab call is the fallback
  if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
    local ok, idx = pcall(C_SpecializationInfo.GetSpecialization)
    if ok and idx then
      local ok2, _, name = pcall(C_SpecializationInfo.GetSpecializationInfo, idx)
      if ok2 and type(name) == "string" and name ~= "" then return name end
    end
  end
  if type(GetTalentTabInfo) ~= "function" then return nil end
  local best, bestName, pts = -1, nil, {}
  for i = 1, 3 do
    local ok, a, b, c, _, e = pcall(GetTalentTabInfo, i)
    if not ok then return nil end
    local name, spent
    if type(a) == "string" then name, spent = a, c else name, spent = b, e end
    spent = tonumber(spent) or 0
    pts[#pts + 1] = spent
    if spent > best then best, bestName = spent, name end
  end
  if best <= 0 then return nil end
  return tostring(bestName or "?") .. " " .. table.concat(pts, "/")
end

local function petTag()
  if not safe(UnitExists, "pet") then return nil end
  local name = safe(UnitName, "pet")
  local fam = safe(UnitCreatureFamily, "pet")
  return tostring(fam or "pet") .. (name and (" (" .. tostring(name) .. ")") or "")
end

local function tagNow()
  local sp, pet = specTag(), petTag()
  if sp and pet then return sp .. " + " .. pet end
  return sp or pet
end

local function zoneKey()
  local z = safe(GetRealZoneText) or "?"
  local sub = safe(GetSubZoneText)
  if type(sub) == "string" and sub ~= "" and sub ~= z then return z .. ": " .. sub end
  return z
end

local function farmFor(key, kind)
  me.farms = me.farms or {}
  local f = me.farms[key]
  if not f then
    f = { kind = kind, time = 0, down = 0, value = 0, vend = 0, coin = 0, sessions = 0,
      loots = 0, skins = 0, deaths = 0, repair = 0, items = {}, skinItems = {}, tags = {} }
    me.farms[key] = f
  end
  f.last = now()
  me.lastFarm = key
  return f
end

local function farmAdd(key, kind, tag, field, amount)
  if not key or not amount or amount == 0 then return end
  local f = farmFor(key, kind)
  f[field] = (f[field] or 0) + amount
  if tag then
    f.tags[tag] = f.tags[tag] or {}
    f.tags[tag][field] = (f.tags[tag][field] or 0) + amount
  end
end

local function farmItems(key, kind, id, count, skinned)
  local f = farmFor(key, kind)
  f.items[id] = (f.items[id] or 0) + count
  if skinned then f.skinItems[id] = (f.skinItems[id] or 0) + count end
end

local function farmNet(f) return (f.value or 0) + (f.coin or 0) - (f.repair or 0) end
local function farmSeconds(f) return (f.time or 0) + (f.down or 0) end
local function farmRate(f)
  local sec = farmSeconds(f)
  if sec < 60 then return nil end
  return farmNet(f) / sec * 3600
end

-- the open-world stopwatch pays its time into its farm a little at a time,
-- so a crash or a forgotten Pause loses at most half a minute
local function creditWorld()
  local w = me and me.world
  if not w or not w.farm then return end
  local e = (w.elapsed or 0) + (w.running and (now() - (w.since or now())) or 0)
  local d = e - (w.credited or 0)
  if d > 0 then
    farmAdd(w.farm, "world", w.tag, "time", d)
    w.credited = e
  end
end

-- where loot, deaths and repairs are being counted right now
local function activeBucket()
  local r = currentRun()
  if r and inInstance then return r, r.inst, "dungeon" end
  local w = me.world
  if w and w.running then return w, w.farm, "world" end
end

-- Was an instance reset noticed between two moments, on any character of the account?
local function resetBetween(a, b, inst)
  for _, c in pairs(db.chars) do
    local ev = c.events
    if type(ev) == "table" then
      for i = #ev, 1, -1 do
        local e = ev[i]
        if type(e) ~= "table" or (e[1] or 0) < a then break end
        if e[2] == "reset" and e[1] <= b and (e[3] == inst or e[3] == "?" or e[3] == nil) then return true end
      end
    end
  end
  return false
end

-- Instances that count against the game's limit of 5 an hour, on this account. An instance
-- holds its slot until one hour after you were last inside it: the hour runs from leaving,
-- not from entering. Each "enter" in the log carries that moment in its sixth field (older
-- entries have none and fall back to the entry time). Walking back into a dungeon that was
-- not reset is the same instance and is marked "same" when logged.
-- Returns the count and the seconds until the next slot frees.
local function instanceInfo()
  local t = now()
  local n, soonest, cut, scan = 0, nil, t - 3600, t - 4 * 3600
  -- exact: every entry that bears on the count was marked "sure" when it was made (see
  -- enterInstance): "same instance or a new one" followed from what the game said.
  local exact = true
  for _, c in pairs(db.chars) do
    local ev = c.events
    if type(ev) == "table" then
      local newest = true
      for i = #ev, 1, -1 do
        local e = ev[i]
        if type(e) ~= "table" or (e[1] or 0) < scan then break end
        if e[2] == "enter" and e[7] ~= "sure" and ((e[6] or e[1]) > cut or (c == me and inInstance and newest)) then exact = false end
        if e[2] == "enter" and e[5] ~= "same" then
          -- still inside it: the newest entry of the character being played
          local inside = newest and c == me and inInstance
          newest = false
          local out = inside and t or (e[6] or e[1])
          if out > cut then
            n = n + 1
            if not inside and (not soonest or out < soonest) then soonest = out end
          end
        end
      end
    end
  end
  -- the game itself said the limit was reached, and no dungeon has let us in since
  if db.capUntil and t < db.capUntil and n < 5 then
    return 5, db.capUntil - t, true   -- the game's own word
  end
  return n, soonest and (soonest + 3600 - t) or 0, exact
end

-- Stamps the instance this character is in, or was last in, as "inside until now".
local function stampInstance()
  local ev = me and me.events
  if type(ev) ~= "table" then return end
  for i = #ev, math.max(1, #ev - 3000), -1 do
    local e = ev[i]
    if type(e) == "table" and e[2] == "enter" and e[5] ~= "same" then e[6] = now() return end
  end
end

---------------------------------------------------------------------------
-- Which instance is this? The game does not say. Nothing in a creature's GUID tells one
-- copy of a dungeon from the next (versions 1.2.0 to 1.2.4 read it that way and were
-- wrong), and inside a dungeon most GUIDs cannot be read at all. What the game does say is
-- "<dungeon> has been reset." So an entry is marked "sure" when its answer follows from
-- that: a new instance after a reset message that was read, or the first visit in hours;
-- the same instance when you walk back in alone, soon, with no reset of any kind between.
-- Everything else is worked out, counted the same way, and shown with a "~".
---------------------------------------------------------------------------
-- Was a reset message read between two moments, on this character, for this dungeon?
function track.resetSeen(a, b, inst)
  local ev = me.events
  for i = #ev, 1, -1 do
    local e = ev[i]
    if type(e) ~= "table" or (e[1] or 0) < a then break end
    if e[2] == "reset" and e[1] <= b and e[3] == inst and e[4] == "msg" then return true end
  end
  return false
end

-- Characters that can share gold and items with this one: the same realm (in Forever,
-- the same ruleset). Entries saved before realms were recorded count as the same.
local function sameRealm(c)
  return c == me or c.realm == nil or c.realm == me.realm
end

-- Gold goal: gold on every character of the realm against a target.
local function accountGold()
  local total = 0
  for key, c in pairs(db.chars) do
    if key == charKey then total = total + (GetMoney() or 0)
    elseif sameRealm(c) then total = total + (c.money or 0) end
  end
  return total
end

local function goalRate()
  local farms = me.farms or {}
  local f = me.lastFarm and farms[me.lastFarm]
  if f and farmSeconds(f) >= 600 then
    local r = farmRate(f)
    if r and r > 0 then return r end
  end
  local net, sec = 0, 0
  for _, ff in pairs(farms) do net = net + farmNet(ff); sec = sec + farmSeconds(ff) end
  if sec >= 600 and net > 0 then return net / sec * 3600 end
end

local function goalText()
  local g = db.goal
  if not g or not g.amount then return nil end
  local have = accountGold()
  local left = g.amount - have
  if left <= 0 then return string.format("%dg reached", math.floor(g.amount / 10000)) end
  local rate = goalRate()
  return string.format("%d/%dg%s", math.floor(have / 10000), math.floor(g.amount / 10000),
    rate and string.format(" (%.1fh)", left / rate) or "")
end

-- One line per run. "extra" is what finishRun knows about the best time.
local function printRun(r, always, extra)
  if not always and opt and opt.chatRuns == false then return end
  local nb = #(r.bosses or {})
  -- the combat log cannot be read in dungeons here, so corpses looted stands in for kills
  local looted = (r.kills or 0) > 0 and ((r.kills or 0) .. " kills") or ((r.loots or 0) .. " looted")
  say(string.format("%s #%d: %s, %s (coin %s, loot %s), %d items, %s, %d %s.%s",
    r.inst or "?", r.n or 0, clock((r.t1 or now()) - r.t0), coins((r.coin or 0) + (r.value or 0)),
    coins(r.coin), coins(r.value), r.items or 0, looted, nb, nb == 1 and "boss" or "bosses", extra or ""))
end

local function startSession(inst, t)
  me.session = { inst = inst, t0 = t, runs = 0, value = 0, coin = 0, runTime = 0,
    downVendor = 0, downOther = 0, items = {} }
  return me.session
end

-- Said once when the limit is reached, and only when the count is exact: a count that was
-- worked out and not read from the game stays in the window, marked "~", and out of chat.
track.capCheck = function()
  local n, freeIn, exact = instanceInfo()
  if n < 5 then ui.capSaid = nil return end
  ui.capped = true
  if exact and not ui.capSaid then
    ui.capSaid = true
    if opt.capWarn ~= false then
      say(string.format("|cffff5555Instance %d of 5 this hour.|r The next slot frees in %s.", math.min(n, 5), clock(math.max(0, freeIn))))
    end
  end
end

local function enterInstance(name, instType, mapID)
  inInstance = true
  local last = me.runs[#me.runs]
  local t = now()
  -- The combat log is not listened to. Forever forbids addons from registering for it
  -- (the game logs a blocked action each time), and what it carried was unreadable anyway.
  if last and last.inst == name and not last.t1 and (t - (last.last or last.t0)) <= 1800 then
    -- a /reload inside the dungeon: same run, keep counting
    logEvent("reload", name)
    return
  end
  if last and last.inst == name and last.t1 and last.leftDead and (t - last.t1) <= RESUME_WINDOW then
    last.deadTime = (last.deadTime or 0) + (t - last.t1)
    last.t1 = nil
    logEvent("reenter", name)
    return
  end
  local s = me.session
  sessionBeforeRun = copySession(s)
  if s and s.inst == name and s.lastLeave and (t - s.lastLeave) <= sessionGap() then
    local gap = t - s.lastLeave
    local vend = math.min(gap, s.gapVendor or 0)
    s.downVendor = s.downVendor + vend
    s.downOther = s.downOther + (gap - vend)
    s.lastGap = gap
    farmAdd(name, "dungeon", nil, "down", gap)
  else
    s = startSession(name, t)
  end
  s.gapVendor = 0
  s.lastLeave = nil
  s.runs = s.runs + 1
  -- The same instance as the last run: the same dungeon, left less than half an hour ago,
  -- and no reset noticed since that run began. It does not count against the hourly limit.
  local same = last ~= nil and last.inst == name and (t - (last.t1 or last.last or last.t0)) <= 1800
    and not resetBetween(last.t0 + 1, t, name)
  me.runs[#me.runs + 1] = { inst = name, type = instType, map = mapID, t0 = t, day = date("%Y-%m-%d"), n = s.runs,
    coin = 0, value = 0, vend = 0, items = 0, kills = 0, bosses = {}, splits = {},
    loots = 0, skins = 0, deaths = 0, tag = tagNow(), same = same or nil }
  runClockStart(me.runs[#me.runs])
  logEvent("enter", name, mapID, same and "same" or nil)
  do
    local ev, sure = me.events, nil
    if same then
      -- in a group someone else can reset it, and the game does not always say so
      sure = not (IsInGroup and IsInGroup())
    else
      local prev   -- this character's entry before this one, into this dungeon, in the last four hours
      for i = #ev - 1, math.max(1, #ev - 3000), -1 do
        local e = ev[i]
        if type(e) ~= "table" or (e[1] or 0) < t - 4 * 3600 then break end
        if e[2] == "enter" and e[3] == name then prev = e break end
      end
      sure = (not prev) or track.resetSeen(prev[1] + 1, t, name)
    end
    if sure and ev[#ev] and ev[#ev][2] == "enter" then ev[#ev][7] = "sure" end
  end
  db.capAt, db.capUntil = nil, nil   -- the game let us in
  if #me.runs > 400 then table.remove(me.runs, 1) end
  track.capCheck()
  if opt.ask ~= false and not db.autoTrack[name] then
    if ui.ShowPrompt then ui.ShowPrompt(name) end
  end
end

-- "No" on the prompt: forget this run and put the farm session back as it was.
local function skipRun()
  local r = openRun()
  if not r or r.skip then return end
  r.skip = true
  me.session = sessionBeforeRun
  logEvent("skip", r.inst)
  say("Not tracking this " .. (r.inst or "dungeon") .. " run.")
end

-- The opposite: start tracking a run that was not being tracked.
local function resumeRun()
  local r = openRun()
  if not r or not r.skip then return end
  r.skip = nil
  local s = me.session
  if s and s.inst == r.inst then
    s.runs = (s.runs or 0) + 1
    s.lastLeave = nil
  else
    s = startSession(r.inst, r.t0)
    s.runs = 1
  end
  r.n = s.runs
  logEvent("unskip", r.inst)
  say("Tracking this " .. (r.inst or "dungeon") .. " run.")
end

local routeFromRun, completeCycle   -- defined with the splits code further down

local function finishRun(r)
  local len = r.t1 - r.t0
  local total = (r.coin or 0) + (r.value or 0)
  -- in and straight out again, nothing killed or looted: not a run. Its time goes to the
  -- farm as downtime, and nothing is said about it.
  if #r.bosses == 0 and total == 0 and (r.loots or 0) == 0 and (r.kills or 0) == 0 and len < 120 then
    if not r.farmed then
      r.farmed, r.trivial = true, true
      farmAdd(r.inst or "?", "dungeon", r.tag, "down", len)
    end
    local s = me.session
    if s and s.inst == r.inst then
      s.lastLeave = r.t1
      s.gapVendor = 0
      s.runs = math.max(0, (s.runs or 1) - 1)   -- give the run number back
    end
    return
  end
  if not r.farmed then
    r.farmed = true
    local key, tag = r.inst or "?", r.tag
    farmAdd(key, "dungeon", tag, "time", math.max(0, len - (r.deadTime or 0)))
    farmAdd(key, "dungeon", tag, "down", r.deadTime or 0)
    farmAdd(key, "dungeon", tag, "value", r.value or 0)
    farmAdd(key, "dungeon", tag, "vend", r.vend or 0)
    farmAdd(key, "dungeon", tag, "coin", r.coin or 0)
    farmAdd(key, "dungeon", tag, "consumes", r.consumes or 0)
    farmAdd(key, "dungeon", tag, "sessions", 1)
    farmAdd(key, "dungeon", tag, "loots", r.loots or 0)
    farmAdd(key, "dungeon", tag, "skins", r.skins or 0)
    farmAdd(key, "dungeon", tag, "deaths", r.deaths or 0)
    for id, n in pairs(r.loot or {}) do farmItems(key, "dungeon", id, n, false) end
    for id, n in pairs(r.skinLoot or {}) do
      local f = farmFor(key, "dungeon")
      f.skinItems[id] = (f.skinItems[id] or 0) + n
    end
  end
  local s = me.session
  if s and s.inst == r.inst then
    s.runTime = s.runTime + len
    s.lastLeave = r.t1
    s.gapVendor = 0
  end
  routeFromRun(r, false)
  local rec = recordsFor(r.inst)
  rec.runs = rec.runs + 1
  rec.value = rec.value + total
  rec.time = rec.time + len
  local nb = #r.bosses
  -- only full-looking runs can set a record: at least one boss, or a real clear without boss data
  local counts = nb > 0 or (((r.kills or 0) >= 5 or (r.loots or 0) >= 5) and len >= 180)
  local extra
  if counts then
    local best = rec.best[nb]
    local what = nb .. (nb == 1 and " boss" or " bosses")
    if not best or len < best.t then
      if best then extra = string.format(" |cff00ff00New best door to door (%s), was %s.|r", what, clock(best.t)) end
      rec.best[nb] = { t = len, day = r.day, value = total }
      r.record = true
    else
      extra = string.format(" Best door to door is %s (%s%s).", clock(best.t), len > best.t and "+" or "", clock(len - best.t))
    end
  end
  printRun(r, false, extra)
end

local function leaveInstance()
  inInstance = false
  stampInstance()
  if track.runLeft then track.runLeft(me.runs[#me.runs]) end
  if ui.HidePrompt then ui.HidePrompt() end
  local skipped = openRun()
  if skipped and skipped.skip then
    skipped.t1 = now()
    skipped.closed = true
    return
  end
  local r = currentRun()
  if r then
    r.t1 = now()
    r.leftDead = UnitIsDeadOrGhost("player") and true or nil
    logEvent("leave", r.inst, r.leftDead)
    if not r.leftDead then
      finishRun(r)
      r.closed = true
    else
      local s = me.session
      if s then s.lastLeave = r.t1 end
    end
  end
end

-- A run left because of a death that was never resumed still has to be counted.
local function closeStale()
  for i = #me.runs, math.max(1, #me.runs - 3), -1 do
    local r = me.runs[i]
    if r and r.t1 and not r.closed and not r.skip and (now() - r.t1) > RESUME_WINDOW then
      r.closed = true
      finishRun(r)
    end
  end
end

-- Resets are often done by another character (log out inside, reset on the party-leader alt,
-- log back in). The saved data is shared by the whole account, so every character's "reset"
-- events are checked, not just this one's.
local function resetSince(since, inst)
  local found
  for _, c in pairs(db.chars) do
    local ev = c.events
    if type(ev) == "table" then
      for i = #ev, 1, -1 do
        local e = ev[i]
        if type(e) ~= "table" or (e[1] or 0) < since then break end
        if e[2] == "reset" and (e[3] == inst or e[3] == "?" or e[3] == nil) then
          if not found or e[1] > found then found = e[1] end
        end
      end
    end
  end
  return found
end

-- Walking into a dungeon that was reset since the last run's final activity is a new run,
-- not a reload and not a corpse run. Close the old run where it stopped.
local function splitOnReset(inst)
  local last = me.runs[#me.runs]
  if not last or last.inst ~= inst or last.closed then return end
  local since = last.t1 or last.last or last.t0
  local when = resetSince(since - 5, inst)
  if not when then return end
  if not last.t1 then last.t1 = since end
  last.leftDead = nil
  last.resetAfter = when
  last.closed = true
  logEvent("resetsplit", inst)
  if not last.skip then finishRun(last) end
end

local function checkZone()
  local inside, instType = IsInInstance()
  local isDungeon = inside and (instType == "party" or instType == "raid")
  if isDungeon and not inInstance then
    local name, _, _, _, _, _, _, mapID = GetInstanceInfo()
    local instName = name or GetRealZoneText() or "?"
    splitOnReset(instName)
    local before = #me.runs
    local prevRun = me.runs[before]
    -- an older run that was never closed (a crash, a long break, another dungeon):
    -- count it where it stopped, before the new one starts
    if prevRun and not prevRun.t1
      and not (prevRun.inst == instName and (now() - (prevRun.last or prevRun.t0)) <= 1800) then
      prevRun.t1 = prevRun.last or prevRun.t0
      prevRun.closed = true
      if not prevRun.skip then pcall(finishRun, prevRun) end
    end
    enterInstance(instName, instType, mapID)
    -- a new instance of the same dungeon: the run-out and reset time of the last real run
    -- is now known. Walk-throughs of the old instance in between are stepped over.
    local started = me.runs[#me.runs]
    if #me.runs > before and prevRun and completeCycle and not started.same then
      local i = before
      while i > 1 and me.runs[i].same and me.runs[i - 1].inst == instName do i = i - 1 end
      pcall(completeCycle, me.runs[i], instName)
    end
  elseif not isDungeon and inInstance then
    leaveInstance()
  elseif not isDungeon then
    -- a run left open by a crash or a reload outside: close it at its last activity
    local r = openRun()
    if r then
      r.t1 = r.last or r.t0
      r.closed = true
      if not r.skip then finishRun(r) end
    end
  elseif isDungeon and inInstance == nil then
    inInstance = true
  end
  if ui.Refresh then ui.Refresh() end
end

---------------------------------------------------------------------------
-- Splits, speedrun style. A route is the order the timed bosses were killed in,
-- found on its own: no boss lists are built in. Each route keeps its best run
-- (cumulative time at every boss). Best segments are kept per "previous boss > boss"
-- pair, so they carry across routes that share a stretch. The player can untick
-- bosses per dungeon; those are still logged but left out of routes and splits.
---------------------------------------------------------------------------
-- a time difference: tenths under a minute ("-3.2"), minutes and seconds above ("+1:07")
local function signed(d)
  local a = math.abs(d)
  local sign = d < 0 and "-" or "+"
  if a < 59.95 then return string.format("%s%.1f", sign, a) end
  return sign .. clock(math.floor(a + 0.5))
end

local function ignored(inst, name)
  local t = me.ignoreBoss and me.ignoreBoss[inst]
  return (t and t[name]) and true or false
end

local function trackedList(inst, bosses)
  local out = {}
  for _, b in ipairs(bosses or {}) do
    if not ignored(inst, b) then out[#out + 1] = b end
  end
  return out
end

-- The extra split that times running out and resetting, when that option is on.
local CYCLE = "Exit & reset"

-- The timed stops of a run in order: its timed bosses, plus the loop split when the
-- player wants run-out and reset time counted and this run has it.
local function orderOf(r)
  local out = trackedList(r.inst, r.bosses)
  if opt.srCycle and r.splits and r.splits[CYCLE] then out[#out + 1] = CYCLE end
  return out
end

local function noteBossSeen(inst, name)
  local rec = recordsFor(inst)
  rec.bossList = rec.bossList or {}
  for _, b in ipairs(rec.bossList) do
    if b == name then return end
  end
  rec.bossList[#rec.bossList + 1] = name
end

local function recordRoute(inst, order, cum, day)
  local rec = recordsFor(inst)
  rec.routes = rec.routes or {}
  local key = table.concat(order, " > ")
  local rt = rec.routes[key]
  if not rt then
    rt = { order = {}, runs = 0 }
    for i, b in ipairs(order) do rt.order[i] = b end
    rec.routes[key] = rt
  end
  rt.runs = rt.runs + 1
  rt.last = now()
  local total = cum[#cum]
  local old = rt.pb and rt.pb.total
  local isBest = not old or total < old
  if isBest then
    rt.pb = { total = total, day = day, splits = {} }
    for i, t in ipairs(cum) do rt.pb.splits[i] = t end
  end
  return rt, isBest, old
end

local function noteSegment(inst, prev, name, seg)
  local rec = recordsFor(inst)
  rec.seg = rec.seg or {}
  local key = (prev or "START") .. ">" .. name
  local old = rec.seg[key]
  if not old or seg < old then rec.seg[key] = seg end
end

-- The best-known route that starts with exactly the timed bosses killed so far.
-- Also returns that list of timed bosses.
local function referenceRoute(r)
  local killed = orderOf(r)
  local rec = me.records[r.inst]
  if not rec or not rec.routes then return nil, killed end
  local best
  for _, rt in pairs(rec.routes) do
    if rt.pb and #rt.order >= #killed then
      local ok = true
      for i, b in ipairs(killed) do
        if rt.order[i] ~= b then ok = false break end
      end
      if ok then
        -- with run-out and reset time counted, a full-loop route beats a boss-only one
        local loop = (opt.srCycle and rt.order[#rt.order] == CYCLE) and 1 or 0
        local bestLoop = (best and opt.srCycle and best.order[#best.order] == CYCLE) and 1 or 0
        if not best or loop > bestLoop
          or (loop == bestLoop and (rt.runs > best.runs
            or (rt.runs == best.runs and (#rt.order > #best.order
              or (#rt.order == #best.order and (rt.last or 0) > (best.last or 0)))))) then
          best = rt
        end
      end
    end
  end
  return best, killed
end

-- Running total of the best segments along a route: the "best segments" comparison.
-- nil when any stretch of the route has never been timed.
local function bestCum(inst, order)
  local rec = me.records[inst]
  if not rec or not rec.seg then return nil end
  local out, total, prev = {}, 0, nil
  for i, name in ipairs(order) do
    local seg = rec.seg[(prev or "START") .. ">" .. name]
    if not seg then return nil end
    total = total + seg
    out[i] = total
    prev = name
  end
  return out
end

local function sumOfBest(inst, order)
  local bc = bestCum(inst, order)
  return bc and bc[#order] or nil
end

local function routeLabel(order)
  local n = #order
  local loop = order[n] == CYCLE
  if loop then n = n - 1 end
  return n .. (n == 1 and " boss" or " bosses") .. (loop and " + reset" or "")
end

-- A finished run becomes (or updates) a route.
routeFromRun = function(r, quiet)
  if r.skip or not r.bosses or not r.inst then return end
  for _, name in ipairs(r.bosses) do noteBossSeen(r.inst, name) end
  local rec = recordsFor(r.inst)
  if rec.routesFrom and (r.t0 or 0) < rec.routesFrom then return end
  local order = orderOf(r)
  if #order == 0 then return end
  -- already recorded with this many bosses: nothing new. A run can be recorded twice when it
  -- completes a known route and then goes on to kill more (that longer order is its own route).
  if r.routed and (r.routedCount or #order) == #order then return end
  local cum, last = {}, 0
  for i, name in ipairs(order) do
    local t = r.splits and r.splits[name]
    if not t or t < last then return end   -- incomplete or out-of-order data: leave it out
    cum[i] = t
    last = t
  end
  last = 0
  for i, name in ipairs(order) do
    noteSegment(r.inst, order[i - 1], name, cum[i] - last)
    last = cum[i]
  end
  r.routed = true
  r.routedCount = #order
  local rt, isBest, old = recordRoute(r.inst, order, cum, r.day)
  if not quiet and isBest and old then
    -- beat an existing best: the window says so, with a chime
    r.newPB, r.newPBn = old, #order
    ui.pulseTill = now() + 10
    if opt.pbSound ~= false and PlaySound then
      pcall(PlaySound, (SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE) or 878, "Master")
    end
  end
  if not quiet and opt.chatRuns ~= false then
    if isBest and old then
      say(string.format("|cff00ff00New best on this route (%s): %s, was %s.|r", routeLabel(order), clock(cum[#cum]), clock(old)))
    elseif isBest then
      say(string.format("New route recorded (%s): %s.", routeLabel(order), clock(cum[#cum])))
    end
  end
  return rt, isBest, old
end

-- Work the routes out again from the run history: after the timed bosses change,
-- after "forget best times", and once for runs recorded before routes existed.
local function rebuildRoutes(inst)
  local rec = recordsFor(inst)
  rec.routes, rec.seg = {}, {}
  for _, r in ipairs(me.runs or {}) do
    if r.inst == inst and (r.t1 or r.closed) then
      r.routed, r.routedCount = nil, nil
      routeFromRun(r, true)
    end
  end
end

local function migrateRoutes()
  for _, r in ipairs(me.runs or {}) do
    if (r.t1 or r.closed) and not r.routed then routeFromRun(r, true) end
  end
end

local function setBossTracked(inst, name, tracked)
  me.ignoreBoss = me.ignoreBoss or {}
  me.ignoreBoss[inst] = me.ignoreBoss[inst] or {}
  me.ignoreBoss[inst][name] = (not tracked) and true or nil
  rebuildRoutes(inst)
end

local function rebuildAllRoutes()
  for inst in pairs(me.records or {}) do rebuildRoutes(inst) end
end

-- Called when the next run of the same dungeon starts: the previous run's full loop
-- (zone in, bosses, run out, reset, zone in again) is now complete.
completeCycle = function(prev, inst)
  if not prev or prev.skip or prev.inst ~= inst or not prev.t1 or not prev.splits then return end
  if prev.splits[CYCLE] or #(prev.bosses or {}) == 0 then return end
  if (now() - prev.t1) >= sessionGap() then return end   -- a break, not a reset
  local total = round1(runElapsed(prev))
  prev.splits[CYCLE] = total            -- always kept, so the option can be switched on later
  if not opt.srCycle then return end
  local ref, killed = referenceRoute(prev)   -- the list now ends with the loop split
  local idx = #killed
  local before = killed[idx - 1]
  local seg = total - (before and prev.splits[before] or 0)
  local rec = recordsFor(inst)
  local oldSeg = rec.seg and rec.seg[(before or "START") .. ">" .. CYCLE]
  prev.gold, prev.deltas = prev.gold or {}, prev.deltas or {}
  prev.segDelta, prev.segDeltaBest, prev.deltasBest = prev.segDelta or {}, prev.segDeltaBest or {}, prev.deltasBest or {}
  if oldSeg and seg < oldSeg then prev.gold[CYCLE] = true end
  if oldSeg then prev.segDeltaBest[CYCLE] = seg - oldSeg end
  local pbSplit = ref and ref.pb.splits[idx]
  if pbSplit then
    prev.deltas[CYCLE] = total - pbSplit
    prev.segDelta[CYCLE] = seg - (pbSplit - (ref.pb.splits[idx - 1] or 0))
  end
  local bc = ref and bestCum(inst, ref.order)
  if bc and bc[idx] then prev.deltasBest[CYCLE] = total - bc[idx] end
  local _, isBest, old = routeFromRun(prev, false)
  if isBest and old then
    ui.flash = { text = "NEW PB " .. clock(total), sub = signed(total - old), till = now() + 20 }
  elseif pbSplit then
    ui.flash = { text = "Last loop " .. clock(total), sub = signed(total - pbSplit), till = now() + 12, plain = true }
  end
end

local function bossDown(name, fight, bestFight)
  local r = currentRun()
  if not r or not name then return end
  for _, b in ipairs(r.bosses) do
    if b == name then return end
  end
  r.bosses[#r.bosses + 1] = name
  -- Entered as "the same instance", yet a boss the last run already killed is alive again:
  -- it was reset after all, by someone whose reset this account did not see. Count it.
  if r.same then
    for i = #me.runs - 1, 1, -1 do
      local prev = me.runs[i]
      if prev.inst == r.inst then
        for _, b in ipairs(prev.bosses or {}) do
          if b == name then r.same = nil end
        end
        break
      end
    end
    if not r.same then
      for i = #me.events, 1, -1 do
        local e = me.events[i]
        if type(e) ~= "table" or (e[1] or 0) < r.t0 then break end
        if e[2] == "enter" and e[1] == r.t0 then e[5], e[7] = nil, "sure" break end   -- proven by the boss
      end
    end
  end
  local split = round1(runElapsed(r))
  r.splits[name] = split
  -- what the run had earned when this boss died: loot value plus coin. Saved only,
  -- so the saved file can answer what each stretch of a run pays.
  r.earnedAt = r.earnedAt or {}
  r.earnedAt[name] = (r.value or 0) + (r.coin or 0)
  noteBossSeen(r.inst, name)
  local rec = recordsFor(r.inst)
  local best = rec.splits[name]
  if not best or split < best then rec.splits[name] = split end
  local fightText = fight and string.format(" Fight %s%s.", clock(fight),
    bestFight and (", best " .. clock(bestFight)) or "") or ""
  if ignored(r.inst, name) then   -- logged, but not part of the splits
    if opt.chatSplits ~= false then say(string.format("%s down at %s (not timed).%s", name, clock(split), fightText)) end
    return
  end

  local ref, killed = referenceRoute(r)
  local prev = killed[#killed - 1]
  local seg = split - (prev and r.splits[prev] or 0)
  local oldSeg = rec.seg and rec.seg[(prev or "START") .. ">" .. name]
  r.gold = r.gold or {}
  r.deltas = r.deltas or {}
  if oldSeg and seg < oldSeg then r.gold[name] = true end
  local pbSplit = ref and ref.pb.splits[#killed]
  if pbSplit then r.deltas[name] = split - pbSplit end
  -- for the speedrun view: time gained or lost on this segment alone, and the
  -- delta against the best-segments comparison, both fixed at the moment of the kill
  r.segDelta, r.segDeltaBest, r.deltasBest = r.segDelta or {}, r.segDeltaBest or {}, r.deltasBest or {}
  if pbSplit then r.segDelta[name] = seg - (pbSplit - (ref.pb.splits[#killed - 1] or 0)) end
  if oldSeg then r.segDeltaBest[name] = seg - oldSeg end
  local bc = ref and bestCum(r.inst, ref.order)
  if bc and bc[#killed] then r.deltasBest[name] = split - bc[#killed] end

  if opt.chatSplits == false then
    -- silent
  elseif pbSplit then
    local d = split - pbSplit
    say(string.format("%s down at %s (%s%s|r vs your best run%s).%s", name, clock(split),
      d <= 0 and "|cff00ff00" or "|cffff5555", signed(d),
      r.gold[name] and ", |cffffd100best segment|r" or "", fightText))
  elseif best then
    local d = split - best
    say(string.format("%s down at %s (best %s, %s%s|r).%s", name, clock(split), clock(best),
      d <= 0 and "|cff00ff00" or "|cffff5555", signed(d), fightText))
  else
    say(string.format("%s down at %s.%s", name, clock(split), fightText))
  end
  -- Like a speedrun timer: a best segment counts the moment it is set, and the run is
  -- saved the moment the last boss of the route dies, not when the dungeon is left.
  noteSegment(r.inst, prev, name, seg)
  if ref and #killed >= #ref.order then routeFromRun(r, false) end
  if ui.Refresh then pcall(ui.Refresh) end   -- show the new split at once, not on the next tick
end

-- The combat log is a fallback for bosses that send no encounter event. In dungeons this
-- client usually hands addons nothing readable from it, so every read is guarded, and after
-- 300 unreadable events in a row the listener is switched off until the next login.
do
  local unreadable, readable = 0, 0
  local function read()
    local _, sub, _, _, _, _, _, destGUID, destName = CombatLogGetCurrentEventInfo()
    if type(sub) ~= "string" then return nil end
    if sub ~= "UNIT_DIED" then return false end
    return true, destGUID, destName
  end
  local function died(destGUID, destName)
    local kind, _, _, _, _, npcID = strsplit("-", destGUID)
    if kind ~= "Creature" and kind ~= "Vehicle" then return end
    npcID = tonumber(npcID)
    local r = currentRun()
    if r then
      r.kills = (r.kills or 0) + 1
      r.last = now()
    end
    logEvent("kill", destName, npcID)
    if npcID and db.bosses[npcID] then bossDown(destName or db.bosses[npcID]) end
  end
  cleu:SetScript("OnEvent", function()
    local ok, isDeath, destGUID, destName = pcall(read)
    if not ok or isDeath == nil then
      unreadable = unreadable + 1
      if unreadable >= 300 and readable == 0 then
        ui.cleuOff = true
        cleu:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
      end
      return
    end
    readable = readable + 1
    if isDeath and destGUID then pcall(died, destGUID, destName) end
  end)
end

local function prefixOf(gs) return gs and gs:match("^(.-)%%s") end
local lootPrefixes, createPrefixes

local function addLoot(bucket, id, count, value, link)
  bucket.value = (bucket.value or 0) + value * count
  bucket.itemCount = (bucket.itemCount or 0) + count
  bucket.items = bucket.items or {}
  bucket.items[id] = (bucket.items[id] or 0) + count
  if not bucket.priciest or value > (bucket.priciest.value or 0) then
    bucket.priciest = { id = id, value = value, link = link }
  end
end

local function onLoot(msg)
  if not lootPrefixes then
    lootPrefixes = { prefixOf(LOOT_ITEM_SELF), prefixOf(LOOT_ITEM_PUSHED_SELF) }
    createPrefixes = { prefixOf(LOOT_ITEM_CREATED_SELF) }
  end
  local kind
  for _, p in ipairs(lootPrefixes) do
    if p and msg:sub(1, #p) == p then kind = "loot" end
  end
  for _, p in ipairs(createPrefixes) do
    if p and msg:sub(1, #p) == p then kind = "create" end
  end
  if not kind then return end
  -- items handed over at a mailbox, the auction house or in a trade are not loot
  track.live()
  if kind == "loot" and not inInstance and (state.mail or state.ah or state.trade) then return end
  local id = tonumber(msg:match("|Hitem:(%d+)"))
  if not id then return end
  local count = tonumber(msg:match("|h|rx(%d+)")) or 1
  local value, sell, market, link = valueOf(id)
  logEvent(kind, id, count, sell, market)
  if kind == "create" then
    if id == REFINED_SALT and db.tracked[SALT_SHAKER] then
      -- fallback if the item cooldown cannot be read a moment from now
      C_Timer.After(3, function()
        readCooldowns()
        local cd = me.cooldowns[SALT_SHAKER]
        if not cd or (cd.readyAt or 0) < now() + 3600 then
          me.cooldowns[SALT_SHAKER] = { name = "Salt Shaker", readyAt = now() + SALT_CD, seen = now(), source = "craft" }
        end
        if me.cooldowns[SALT_SHAKER].source == "craft" then
          say("Salt Shaker used. I will remind you in " .. dur((me.cooldowns[SALT_SHAKER].readyAt or 0) - now()) .. ".")
        end
      end)
    end
    return
  end
  local skinned = (now() - lastSkinAt) <= 4
  local r = currentRun()
  if r and inInstance then
    if skinned then
      r.skinLoot = r.skinLoot or {}
      r.skinLoot[id] = (r.skinLoot[id] or 0) + count
    end
    r.items = (r.items or 0) + count
    r.vend = (r.vend or 0) + sell * count
    r.value = (r.value or 0) + value * count
    if not r.priciest or value > (r.priciest.value or 0) then r.priciest = { id = id, value = value, link = link } end
    r.loot = r.loot or {}
    r.loot[id] = (r.loot[id] or 0) + count
    r.last = now()
    track.gotLoot(id, count)
    local s = me.session
    if s then addLoot(s, id, count, value, link) end
  elseif me.world and me.world.running then
    local w = me.world
    addLoot(w, id, count, value, link)
    w.vend = (w.vend or 0) + sell * count
    if w.farm then
      farmAdd(w.farm, "world", w.tag, "value", value * count)
      farmAdd(w.farm, "world", w.tag, "vend", sell * count)
      farmItems(w.farm, "world", id, count, skinned)
    end
  end
end

---------------------------------------------------------------------------
-- Consumables used, for the "TGPH" row: gold per hour after what the farming cost you.
-- Read from the bags: a potion, elixir, food, bandage or arrow whose count went down, and
-- that was not sold, mailed, banked, auctioned or traded away. Each one costs what the
-- same item would have counted for as loot, so a potion you loot and drink comes to zero.
---------------------------------------------------------------------------
do
local bagPrev          -- bag contents at the last look (item id -> count); nil until the first
local bagQuietUntil = 0   -- a window that moves items out of the bags was open until about now

local function isConsumable(id)
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  local _, _, _, _, _, classID = safe(f, id)
  return classID == 0 or classID == 6, classID   -- Consumable, Projectile (arrows and bullets)
end

local function movingItems()
  return state.merchant or state.mail or state.ah or state.trade or state.bank
end
function track.bagsQuiet(seconds) bagQuietUntil = math.max(bagQuietUntil, now() + (seconds or 4)) end

local function noteUsed(id, count, classID)
  local value = (valueOf(id) or 0) * count
  if classID ~= 6 then logEvent("use", id, count, value) end   -- not every arrow: that would be a line per shot
  if value <= 0 then return end
  local r = currentRun()
  local s = me.session
  if r and inInstance then
    r.consumes = (r.consumes or 0) + value
    r.used = r.used or {}
    r.used[id] = (r.used[id] or 0) + count
    if s then s.consumes = (s.consumes or 0) + value end
  elseif me.world and me.world.running then
    local w = me.world
    w.consumes = (w.consumes or 0) + value
    if w.farm then farmAdd(w.farm, "world", w.tag, "consumes", value) end
  elseif s and s.lastLeave and (now() - s.lastLeave) <= sessionGap() then
    -- between two runs of a farm: rebuffing and eating at the door belong to it
    s.consumes = (s.consumes or 0) + value
    local f = me.farms and me.lastFarm and me.farms[me.lastFarm]
    if f then f.consumes = (f.consumes or 0) + value end
  end
end

-- The bags changed: take the usual snapshot, then see what was used since the last look.
function track.bagsChanged()
  track.live()
  snapBags()
  local b = me.bags
  if type(b) ~= "table" or type(b.items) ~= "table" or (b.total or 0) == 0 then return end   -- bags not readable right now
  local prev = bagPrev
  bagPrev = {}
  for id, n in pairs(b.items) do bagPrev[id] = n end
  if not prev or movingItems() or now() < bagQuietUntil then return end
  for id, had in pairs(prev) do
    local gone = had - (b.items[id] or 0)
    if gone > 0 then
      local yes, classID = isConsumable(id)
      if yes then pcall(noteUsed, id, gone, classID) end
    end
  end
end
-- At login the bags are only looked at, never compared: what happened while logged out is not a cost.
function track.syncBags()
  bagPrev = nil
  track.bagsQuiet(5)
  track.bagsChanged()
end
end

---------------------------------------------------------------------------
-- Loot that comes by mail. A boss you kill and do not loot has its loot mailed to you by
-- "Steamwheedle Lost and Found" (subject "Lost Item"). GoldSplit notices the unlooted kill,
-- marks gold per hour as waiting for it, and counts the items when they leave the mailbox,
-- whoever takes them out: the game's mail window, TradeSkillMaster or any other addon.
-- The mail does not say which dungeon it is from, so it is credited to the farm whose
-- bosses were left unlooted, else to the last farm. It never touches a run's splits.
---------------------------------------------------------------------------
do
  -- A window the game has stopped interacting with is closed, whatever was (not) reported.
  function track.live()
    local P, T = C_PlayerInteractionManager, Enum and Enum.PlayerInteractionType
    if not (P and P.IsInteractingWithNpcOfType and type(T) == "table") then return end
    local function gone(kind)
      if kind == nil then return false end
      local ok, v = pcall(P.IsInteractingWithNpcOfType, kind)
      return ok and v == false
    end
    if state.mail and gone(T.MailInfo) then state.mail = false end
    if state.ah and gone(T.Auctioneer) then state.ah = false end
    if state.bank and gone(T.Banker) then state.bank = false end
    if state.merchant and gone(T.Merchant) then state.merchant = false end
  end

  -- Was the last boss of this run looted? Anything picked up since the kill counts as looted.
  local function mark(r) return (r.loots or 0) + (r.items or 0) + (r.coin or 0) end
  local function settle(r)
    if not r or not r.killMark then return end
    if mark(r) == r.killMark then
      local u = me.unlooted or { n = 0, since = now() }
      u.n, u.farm = u.n + 1, r.inst
      me.unlooted = u
      r.unlooted = (r.unlooted or 0) + 1
    end
    r.killMark = nil
  end
  function track.bossKilled()
    local r = currentRun()
    if not r then return end
    settle(r)
    r.killMark = mark(r)
  end
  function track.runLeft(r) pcall(settle, r) end
  -- Bosses left unlooted whose mail has not been collected yet. Mail is kept for 30 days.
  function track.unlooted()
    local u = me and me.unlooted
    if not u or (u.n or 0) <= 0 then return 0 end
    if (now() - (u.since or 0)) > 30 * 86400 then me.unlooted = nil return 0 end
    return u.n
  end

  local prev, prevTotal          -- item counts in Lost Item mails at the last look; nil until the mailbox is read
  local batch = { n = 0, value = 0 }
  local function lost(sender, subject)
    if issecretvalue and (issecretvalue(sender) or issecretvalue(subject)) then return false end
    return (type(sender) == "string" and sender:find("Lost and Found", 1, true) ~= nil) or subject == "Lost Item"
  end
  local function scan()
    if not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxItem) then return nil end
    local shown, total = safe(GetInboxNumItems)
    shown = tonumber(shown)
    if not shown then return nil end
    local items = {}
    for i = 1, shown do
      local _, _, sender, subject = safe(GetInboxHeaderInfo, i)
      if lost(sender, subject) then
        for j = 1, 16 do
          local _, id, _, count = safe(GetInboxItem, i, j)
          id = tonumber(id)
          if id then items[id] = (items[id] or 0) + (tonumber(count) or 1) end
        end
      end
    end
    return items, tonumber(total) or shown
  end
  local function credit(id, count)
    local value, sell, market, link = valueOf(id)
    value, sell = value or 0, sell or 0
    local u = me.unlooted
    local key = (u and u.farm) or me.lastFarm
    logEvent("lostmail", id, count, sell, market)
    track.gotLoot(id, count)
    if key and me.farms and me.farms[key] then
      local kind = me.farms[key].kind or "dungeon"
      farmAdd(key, kind, nil, "value", value * count)
      farmAdd(key, kind, nil, "vend", sell * count)
      farmAdd(key, kind, nil, "mailed", value * count)
      farmItems(key, kind, id, count, false)
    end
    local s = me.session
    if s and (not key or s.inst == key) then addLoot(s, id, count, value, link) end
    batch.n, batch.value, batch.farm = batch.n + count, batch.value + value * count, key
    later("lostmail", 3, function()
      me.unlooted = nil     -- the mail is in: gold per hour is whole again
      say(string.format("Lost and Found: %d %s worth %s counted%s.", batch.n, batch.n == 1 and "item" or "items", coins(batch.value),
        batch.farm and (" for " .. tostring(batch.farm)) or ""))
      batch = { n = 0, value = 0 }
      if ui.Refresh then ui.Refresh() end
    end)
  end
  -- The inbox changed. An item that was in a Lost Item mail and no longer is, was collected.
  function track.mailChanged()
    local cur, total = scan()
    if not cur then return end
    if prev and total <= (prevTotal or total) then
      for id, had in pairs(prev) do
        local gone = had - (cur[id] or 0)
        if gone > 0 then pcall(credit, id, gone) end
      end
    end
    prev, prevTotal = cur, total
  end
  function track.mailReset() prev, prevTotal = nil, nil end
end

local function onMoney()
  track.live()
  local m = GetMoney()
  local delta = m - (lastMoney or m)
  lastMoney = m
  if delta == 0 then return end
  local reason
  if state.merchant then reason = "vendor"
  elseif state.mail then reason = "mail"
  elseif state.ah then reason = "ah"
  elseif state.trainer then reason = "trainer"
  elseif state.trade then reason = "trade"
  elseif delta > 0 then reason = "loot"
  else reason = "other" end
  logEvent("money", delta, reason)
  snapMoney(reason)
  if reason == "loot" then
    local r = currentRun()
    if r and inInstance then
      r.coin = (r.coin or 0) + delta
      r.last = now()
      if me.session then me.session.coin = (me.session.coin or 0) + delta end
    elseif me.world and me.world.running then
      me.world.coin = (me.world.coin or 0) + delta
      farmAdd(me.world.farm, "world", me.world.tag, "coin", delta)
    end
  end
  -- a repair shows up as the merchant's repair bill shrinking while gold goes down
  if state.merchant and delta < 0 and merchantRepair and merchantRepair > 0 then
    local left = tonumber((safe(GetRepairAllCost))) or 0
    if left < merchantRepair then
      local paid = math.min(merchantRepair - left, -delta)
      merchantRepair = left
      logEvent("repair", paid, me.lastFarm)
      local f = me.farms and me.lastFarm and me.farms[me.lastFarm]
      if f then f.repair = (f.repair or 0) + paid end
    end
  end
end

-- Open-world tracker: started and paused by hand, like a stopwatch.
local function worldElapsed()
  local w = me.world
  if not w then return 0 end
  return (w.elapsed or 0) + (w.running and (now() - w.since) or 0)
end

local function worldToggle()
  me.world = me.world or { elapsed = 0, value = 0, coin = 0, items = {} }
  local w = me.world
  if w.running then
    w.elapsed = worldElapsed()
    w.running = false
    creditWorld()
  else
    if not w.farm then
      -- a fresh stopwatch belongs to the place where it was started
      w.farm = zoneKey()
      w.tag = tagNow()
      w.credited = w.elapsed or 0
      farmAdd(w.farm, "world", w.tag, "sessions", 1)
      logEvent("worldstart", w.farm, w.tag)
    end
    w.running = true
    w.since = now()
  end
end

local function worldReset()
  creditWorld()
  me.world = { elapsed = 0, value = 0, coin = 0, items = {} }
end

---------------------------------------------------------------------------
-- Windows. Everything is drawn with flat colour and text: the addon ships no image
-- files of its own or anyone else's.
---------------------------------------------------------------------------
local ACCENT = { 0.94, 0.71, 0.16 }   -- GoldSplit's gold, the same as in its logo
local SIDES = { "RIGHT", "LEFT", "BOTTOM" }
local TITLE_H, ROW_H, LOOT_ROW_H, MAX_ROWS, MAX_LOOT_ROWS = 30, 20, 20, 16, 20
local MIN_W, MAX_W = 190, 380
local MIN_H, MAX_H = 110, 520
local CHROME_H = TITLE_H + 6 + 30   -- title bar, gap, button strip
local LOOT_MIN_W, LOOT_MAX_W = 150, 600
local FONT = "GameFontHighlight"
local openOptions

local function perHour(amount, seconds)
  if not seconds or seconds < 30 then return coins(0) end
  return coins(amount / seconds * 3600)
end

local function fill(frame, layer, r, g, b, a)
  local tex = frame:CreateTexture(nil, layer or "BACKGROUND")
  tex:SetAllPoints(frame)
  tex:SetColorTexture(r, g, b, a)
  return tex
end

local function flatButton(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, 20)
  fill(b, "BACKGROUND", 0.1, 0.1, 0.1, 1)
  local hl = fill(b, "HIGHLIGHT", 0.2, 0.2, 0.2, 1)
  if hl.SetBlendMode then hl:SetBlendMode("ADD") end
  local fs = b:CreateFontString(nil, "OVERLAY", FONT)
  fs:SetPoint("CENTER", b, "CENTER", 0, 0)
  fs:SetText(text)
  b.Label = fs
  if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end
  b:SetScript("OnClick", function(_, mouse) onClick(mouse); if ui.Refresh then ui.Refresh() end end)
  return b
end

-- The thin gold line under a title bar.
local function accentLine(bar)
  local t = bar:CreateTexture(nil, "ARTWORK")
  t:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
  t:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
  t:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
  t:SetHeight(1)
  return t
end

-- The small buttons in a title bar. "close" is a letter X that lights up red.
-- "toggle" is a plus drawn from two thin bars; it turns into a minus while its
-- section is open.
local function barButton(parent, kind)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(20, 20)
  if kind == "close" then
    fill(b, "HIGHLIGHT", 0.80, 0.16, 0.16, 0.55)
    local fs = b:CreateFontString(nil, "OVERLAY", FONT)
    fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    fs:SetText("|cffd0d0d0X|r")
  else
    fill(b, "HIGHLIGHT", ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    local function bar(w, h)
      local t = b:CreateTexture(nil, "ARTWORK")
      t:SetColorTexture(0.82, 0.82, 0.82, 1)
      t:SetSize(w, h)
      t:SetPoint("CENTER", b, "CENTER", 0, 0)
      return t
    end
    bar(12, 2)
    b.Upright = bar(2, 12)
    b.SetOpen = function(self, open)
      if open then self.Upright:Hide() else self.Upright:Show() end
    end
  end
  return b
end

-- A plain tooltip on hover. Switched off with the "Tooltips" tick box in the settings window.
local function tip(frame, title, text)
  if not frame or not frame.SetScript then return end
  frame:SetScript("OnEnter", function(self)
    if not GameTooltip or (opt and opt.tips == false) then return end
    pcall(function()
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(title, 1, 0.82, 0)
      if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
  end)
  frame:SetScript("OnLeave", function() if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end end)
end

-- "Track this run?" prompt. Our own small window, so nothing of Blizzard's popup system is touched.
local PROMPT_TIMEOUT = 45
local function buildPrompt()
  if ui.prompt then return ui.prompt end
  local fr = CreateFrame("Frame", "GoldSplitPrompt", UIParent)
  ui.prompt = fr
  fr:SetSize(300, 92)
  fr:SetFrameStrata("DIALOG")
  fr:SetClampedToScreen(true)
  fr:EnableMouse(true)
  fr:SetPoint("TOP", UIParent, "TOP", 0, -160)
  fill(fr, "BACKGROUND", 0.03, 0.03, 0.03, 0.85)
  local bar = CreateFrame("Frame", nil, fr)
  bar:SetPoint("TOPLEFT", fr, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", fr, "TOPRIGHT", 0, 0)
  bar:SetHeight(TITLE_H)
  fill(bar, "BACKGROUND", 0, 0, 0, 1)
  accentLine(bar)
  local title = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  title:SetPoint("CENTER", bar, "CENTER", 0, 0)
  title:SetText("GoldSplit")
  fr.Text = fr:CreateFontString(nil, "OVERLAY", FONT)
  fr.Text:SetPoint("TOP", bar, "BOTTOM", 0, -9)
  fr.Yes = flatButton(fr, "Yes", 80, function() fr:Hide() end)
  fr.No = flatButton(fr, "No", 80, function() fr:Hide(); skipRun() end)
  fr.Always = flatButton(fr, "Always here", 100, function()
    fr:Hide()
    if fr.inst then
      db.autoTrack[fr.inst] = true
      say("I will always track " .. fr.inst .. " without asking. Undo with /gsplit ask.")
    end
  end)
  fr.Yes:SetPoint("BOTTOMLEFT", fr, "BOTTOMLEFT", 10, 10)
  fr.No:SetPoint("LEFT", fr.Yes, "RIGHT", 10, 0)
  fr.Always:SetPoint("LEFT", fr.No, "RIGHT", 10, 0)
  -- no answer means yes: keep tracking and get out of the way
  fr:SetScript("OnUpdate", function(self, elapsed)
    self.left = (self.left or PROMPT_TIMEOUT) - elapsed
    if self.left <= 0 then self:Hide() end
  end)
  fr:Hide()
  return fr
end

ui.ShowPrompt = function(name)
  local fr = buildPrompt()
  fr.inst = name
  fr.left = PROMPT_TIMEOUT
  fr.Text:SetText("Track this " .. (name or "dungeon") .. " run?")
  fr:Show()
end

ui.HidePrompt = function()
  if ui.prompt then ui.prompt:Hide() end
end

local function cycleSide()
  local cur = opt.lootSide or "RIGHT"
  for i, sd in ipairs(SIDES) do
    if sd == cur then opt.lootSide = SIDES[i % #SIDES + 1] break end
  end
  opt.lootShown = true
end

-- The window keeps the size the user gave it. The rows share the space between the title bar
-- and the buttons, and the text shrinks or grows with them.
local baseFont, baseFlags
local function layoutRows(height)
  local rows = math.max(1, ui.rowCount or 7)
  local rowH = math.max(4, (height - CHROME_H) / rows)
  local size = math.max(6, math.min(16, rowH * 0.6))
  if not baseFont and GameFontHighlight and GameFontHighlight.GetFont then
    local path, _, flags = GameFontHighlight:GetFont()
    baseFont, baseFlags = path, flags
  end
  for i, row in ipairs(ui.rows) do
    local y = -(TITLE_H + 6) - (i - 1) * rowH
    local label, value = row.label, row.value
    if label.ClearAllPoints then
      label:ClearAllPoints()
      label:SetPoint("TOPLEFT", ui.frame, "TOPLEFT", 5, y)
      value:ClearAllPoints()
      value:SetPoint("TOPRIGHT", ui.frame, "TOPRIGHT", -8, y)
      value:SetPoint("LEFT", label, "RIGHT", 6, 0)
    end
    if label.SetHeight then label:SetHeight(rowH); value:SetHeight(rowH) end
    if baseFont and label.SetFont then
      label:SetFont(baseFont, size, baseFlags)
      value:SetFont(baseFont, size, baseFlags)
    end
  end
  ui.fontSize = size
end

-- Size, scale, opacity, loot dock: everything the options can change.
function ui.Apply()
  local fr, lf = ui.frame, ui.loot
  if not fr then return end
  local width = math.max(MIN_W, math.min(MAX_W, opt.width or 220))
  local rows = math.max(1, ui.rowCount or 7)
  -- no size set by hand yet: 20 pixels a row. Otherwise the size the user dragged it to,
  -- but never so small that the rows would overlap.
  local height = opt.height or (CHROME_H + rows * ROW_H)
  height = math.max(MIN_H, CHROME_H + rows * 9, math.min(MAX_H, height))
  fr:SetScale(opt.scale or 1)
  fr:SetSize(width, height)
  if fr.SetResizeBounds then fr:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H) end
  layoutRows(height)
  ui.bg:SetColorTexture(0.03, 0.03, 0.03, opt.alpha or 0.7)
  ui.lootBg:SetColorTexture(0.03, 0.03, 0.03, opt.alpha or 0.7)
  for i, row in ipairs(ui.rows) do
    if i <= rows then row.label:Show(); row.value:Show() else row.label:Hide(); row.value:Hide() end
  end
  if opt.locked then ui.grip:Hide() else ui.grip:Show() end
  local side = opt.lootSide or "RIGHT"
  lf:ClearAllPoints()
  if side == "LEFT" then lf:SetPoint("TOPRIGHT", fr, "TOPLEFT", 0, 0)
  elseif side == "BOTTOM" then lf:SetPoint("TOPLEFT", fr, "BOTTOMLEFT", 0, 0)
  else lf:SetPoint("TOPLEFT", fr, "TOPRIGHT", 0, 0) end
  -- Docked on a side: always exactly as tall as the main window, rows stretched a little to fill it.
  -- Docked below: as many rows as the options say.
  local lootRows, rowH, lootHeight
  if side ~= "BOTTOM" then
    lootHeight = height
    lootRows = math.max(1, math.min(MAX_LOOT_ROWS, math.floor(height / LOOT_ROW_H)))
    rowH = lootHeight / lootRows
  else
    lootRows = math.max(3, math.min(MAX_LOOT_ROWS, opt.lootRows or 8))
    rowH = LOOT_ROW_H
    lootHeight = lootRows * rowH
  end
  ui.lootFit = lootRows
  local lootWidth = opt.lootWidth or (side == "BOTTOM" and width or math.floor(width * 1.5))
  lootWidth = math.max(LOOT_MIN_W, math.min(LOOT_MAX_W, lootWidth))
  lf:SetSize(lootWidth, lootHeight)
  if lf.SetResizeBounds then lf:SetResizeBounds(LOOT_MIN_W, lootHeight, LOOT_MAX_W, lootHeight) end
  for i, row in ipairs(ui.lootRows) do
    row.frame:ClearAllPoints()
    row.frame:SetHeight(rowH)
    row.frame:SetPoint("TOPLEFT", lf, "TOPLEFT", 0, -(i - 1) * rowH)
    row.frame:SetPoint("RIGHT", lf, "RIGHT", 0, 0)
  end
  -- the grip sits on the corner that is free to move: bottom-left when docked on the left
  ui.lootGrip:ClearAllPoints()
  ui.lootGrip:SetPoint(side == "LEFT" and "BOTTOMLEFT" or "BOTTOMRIGHT", lf, side == "LEFT" and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, 0)
  if opt.locked then ui.lootGrip:Hide() else ui.lootGrip:Show() end
  for i, row in ipairs(ui.lootRows) do
    if i <= lootRows then row.frame:Show() else row.frame:Hide() end
  end
  if opt.lootShown then lf:Show() else lf:Hide() end
end

local function buildWindow()
  if ui.frame then return end
  local fr = CreateFrame("Frame", "GoldSplitFrame", UIParent)
  ui.frame = fr
  fr:SetFrameStrata("MEDIUM")
  fr:SetClampedToScreen(true)
  fr:SetMovable(true)
  if fr.SetResizable then fr:SetResizable(true) end
  fr:EnableMouse(true)
  fr:RegisterForDrag("LeftButton")
  fr:SetScript("OnDragStart", function(self) if not opt.locked then self:StartMoving() end end)
  fr:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    db.window = db.window or {}
    db.window.point, db.window.rel, db.window.x, db.window.y = point, rel, x, y
  end)
  ui.bg = fill(fr, "BACKGROUND", 0.03, 0.03, 0.03, 0.7)
  local w = db.window
  if w and w.point then fr:SetPoint(w.point, UIParent, w.rel or w.point, w.x or 0, w.y or 0)
  else fr:SetPoint("CENTER", UIParent, "CENTER", 320, 120) end

  -- title bar
  local bar = CreateFrame("Frame", nil, fr)
  bar:SetPoint("TOPLEFT", fr, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", fr, "TOPRIGHT", 0, 0)
  bar:SetHeight(TITLE_H)
  fill(bar, "BACKGROUND", 0, 0, 0, 1)
  ui.title = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  ui.title:SetPoint("LEFT", bar, "LEFT", 28, 0)
  ui.title:SetPoint("RIGHT", bar, "RIGHT", -28, 0)
  ui.title:SetJustifyH("CENTER")
  ui.title:SetWordWrap(false)

  accentLine(bar)
  local close = barButton(bar, "close")
  close:SetPoint("TOPLEFT", fr, "TOPLEFT", 5, -5)
  close:SetScript("OnClick", function()
    opt.shown = false
    fr:Hide()
    say("Main window hidden. /gsplit show brings it back.")
    if ui.SyncOptions then ui.SyncOptions() end
  end)
  tip(close, "Hide", "Hides this window. The splits window is separate and stays. /gsplit show brings this one back.")

  -- plus and minus: opens and closes the session details rows
  local check = barButton(bar, "toggle")
  ui.detailCheck = check
  check:SetPoint("TOPRIGHT", fr, "TOPRIGHT", -5, -5)
  check:SetOpen(opt.details)
  check:SetScript("OnClick", function(self)
    opt.details = not opt.details
    self:SetOpen(opt.details)
    ui.Refresh()
    if ui.SyncOptions then ui.SyncOptions() end
  end)
  tip(check, "Session details", "Extra rows: session total, gold per hour inside runs, time spent vendoring and other downtime.")

  ui.rows = {}
  for i = 1, MAX_ROWS do
    local y = -(TITLE_H + 6) - (i - 1) * ROW_H
    local label = fr:CreateFontString(nil, "OVERLAY", FONT)
    label:SetPoint("TOPLEFT", fr, "TOPLEFT", 5, y)
    label:SetJustifyH("LEFT")
    local value = fr:CreateFontString(nil, "OVERLAY", FONT)
    value:SetPoint("TOPRIGHT", fr, "TOPRIGHT", -8, y)
    value:SetPoint("LEFT", label, "RIGHT", 6, 0)
    value:SetJustifyH("RIGHT")
    value:SetWordWrap(false)
    -- A hover area over the row, switched on only while the row shows a warning. It hands
    -- dragging and clicks on to the window, so the window behaves the same under it.
    local hit = CreateFrame("Frame", nil, fr)
    hit:SetPoint("TOPLEFT", fr, "TOPLEFT", 5, y)
    hit:SetPoint("TOPRIGHT", fr, "TOPRIGHT", -8, y)
    hit:SetHeight(ROW_H)
    hit:EnableMouse(false)
    hit:RegisterForDrag("LeftButton")
    hit:SetScript("OnDragStart", function() local h = fr:GetScript("OnDragStart"); if h then h(fr) end end)
    hit:SetScript("OnDragStop", function() local h = fr:GetScript("OnDragStop"); if h then h(fr) end end)
    hit:SetScript("OnMouseUp", function(_, button) local h = fr:GetScript("OnMouseUp"); if h then h(fr, button) end end)
    hit:SetScript("OnEnter", function(self)
      if not GameTooltip or not self.warn or (opt and opt.tips == false) then return end
      pcall(function()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.warn[1], 1, 0.82, 0)
        GameTooltip:AddLine(self.warn[2], 1, 1, 1, true)
        GameTooltip:Show()
      end)
    end)
    hit:SetScript("OnLeave", function() if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end end)
    ui.rows[i] = { label = label, value = value, hit = hit }
  end

  -- The first button follows what is going on. In a dungeon it stops or starts tracking
  -- the run (stopping takes a second click). Anywhere else it is the open-world stopwatch.
  ui.worldButton = flatButton(fr, "Start", 50, function()
    local open = openRun()
    if inInstance and open then
      if open.skip then
        resumeRun()
      elseif ui.stopArmed and now() <= ui.stopArmed then
        ui.stopArmed = nil
        if ui.HidePrompt then ui.HidePrompt() end
        skipRun()
      else
        ui.stopArmed = now() + 4
      end
    else
      worldToggle()
    end
  end)
  ui.worldButton:SetPoint("BOTTOMLEFT", fr, "BOTTOMLEFT", 5, 5)
  -- Reset: left click resets your instances, the same as the game's own "Reset all
  -- instances". It only ever happens on that click. Right click clears the counters.
  local reset = flatButton(fr, "Reset", 50, function(mouse)
    if mouse == "RightButton" then
      if inInstance then
        local r = currentRun()
        if r then startSession(r.inst, r.t0).runs = 1; r.n = 1 end
      else
        worldReset()
        me.session = nil
      end
      say("Session counters cleared. Farm totals and best times are kept.")
    else
      ui.ResetInstances()
    end
  end)
  reset:SetPoint("LEFT", ui.worldButton, "RIGHT", 4, 0)
  tip(ui.worldButton, "Start, Pause, Stop", "In a dungeon: Stop ends tracking of this run (click twice), Start tracks a run that was not tracked. Outside: starts and pauses the open-world stopwatch.")
  tip(reset, "Reset instances", "Left click: reset all your instances, like the game's own option. The game refuses if you are inside or do not lead your group. Right click: clear this session's counters.")

  -- loot list
  local lf = CreateFrame("Frame", "GoldSplitLootFrame", fr)
  ui.loot = lf
  ui.lootBg = fill(lf, "BACKGROUND", 0.03, 0.03, 0.03, 0.7)
  ui.lootRows = {}
  for i = 1, MAX_LOOT_ROWS do
    local row = CreateFrame("Frame", nil, lf)
    row:SetHeight(LOOT_ROW_H)
    row:SetPoint("TOPLEFT", lf, "TOPLEFT", 0, -(i - 1) * LOOT_ROW_H)
    row:SetPoint("RIGHT", lf, "RIGHT", 0, 0)
    local value = row:CreateFontString(nil, "OVERLAY", FONT)
    value:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    value:SetJustifyH("RIGHT")
    local name = row:CreateFontString(nil, "OVERLAY", FONT)
    name:SetPoint("LEFT", row, "LEFT", 5, 0)
    name:SetPoint("RIGHT", value, "LEFT", -5, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    ui.lootRows[i] = { frame = row, name = name, value = value }
  end

  if lf.SetResizable then lf:SetResizable(true) end
  local lgrip = CreateFrame("Button", nil, lf)
  ui.lootGrip = lgrip
  lgrip:SetSize(16, 16)
  lgrip:SetPoint("BOTTOMRIGHT", lf, "BOTTOMRIGHT", 0, 0)
  lgrip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  lgrip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  lgrip:SetScript("OnMouseDown", function()
    if opt.locked or not lf.StartSizing then return end
    ui.sizing = "loot"
    lf:StartSizing((opt.lootSide == "LEFT") and "BOTTOMLEFT" or "BOTTOMRIGHT")
  end)
  local function lootSizeDone()
    if ui.sizing ~= "loot" then return end
    ui.sizing = nil
    lf:StopMovingOrSizing()
    opt.lootWidth = math.floor(math.max(LOOT_MIN_W, math.min(LOOT_MAX_W, lf:GetWidth() or 330)) + 0.5)
    ui.Apply()
    ui.Refresh()
    if ui.SyncOptions then ui.SyncOptions() end
  end
  lgrip:SetScript("OnMouseUp", lootSizeDone)
  -- safety net: if the button release is missed, finish as soon as the mouse button is up
  lgrip:SetScript("OnUpdate", function()
    if ui.sizing == "loot" and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then lootSizeDone() end
  end)

  -- left click shows or hides the loot list, right click moves it to the next side
  ui.lootButton = flatButton(fr, "Loot", 44, function(mouse)
    if mouse == "RightButton" then cycleSide() else opt.lootShown = not opt.lootShown end
    ui.Apply()
  end)
  ui.lootButton:SetPoint("LEFT", reset, "RIGHT", 4, 0)
  tip(ui.lootButton, "Loot list", "Left click: show or hide. Right click: move it to the next side.")

  local gear = CreateFrame("Button", nil, fr)
  gear:SetSize(20, 20)
  gear:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", -16, 5)
  gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
  gear:SetHighlightTexture("Interface\\Buttons\\UI-OptionsButton")
  gear:SetScript("OnClick", function() if openOptions then openOptions() end end)
  tip(gear, "Settings", "Windows, speedrun splits, tracking and your farms.")

  local grip = CreateFrame("Button", nil, fr)
  ui.grip = grip
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", 0, 0)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetScript("OnMouseDown", function()
    if opt.locked or not fr.StartSizing then return end
    ui.sizing = "main"
    fr:StartSizing("BOTTOMRIGHT")
  end)
  local function mainSizeDone()
    if ui.sizing ~= "main" then return end
    ui.sizing = nil
    fr:StopMovingOrSizing()
    opt.width = math.floor(math.max(MIN_W, math.min(MAX_W, fr:GetWidth() or 220)) + 0.5)
    opt.height = math.floor(math.max(MIN_H, math.min(MAX_H, fr:GetHeight() or 200)) + 0.5)
    local point, _, rel, x, y = fr:GetPoint()
    db.window = db.window or {}
    db.window.point, db.window.rel, db.window.x, db.window.y = point, rel, x, y
    ui.Apply()
    if ui.SyncOptions then ui.SyncOptions() end
  end
  grip:SetScript("OnMouseUp", mainSizeDone)
  -- while dragging, refit the text live and keep a side-docked loot list the same height
  fr:SetScript("OnSizeChanged", function(self, _, h)
    if ui.sizing ~= "main" then return end
    h = h or self:GetHeight()
    layoutRows(h)
    if (opt.lootSide or "RIGHT") ~= "BOTTOM" and ui.loot and ui.loot.SetHeight then ui.loot:SetHeight(h) end
  end)
  grip:SetScript("OnUpdate", function()
    if ui.sizing == "main" and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then mainSizeDone() end
  end)

  ui.Apply()
end

local function iconOf(id)
  local f = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  local tex = safe(f, id)
  return tex and ("|T" .. tex .. ":0|t ") or ""
end

local function fillLoot(items)
  local list = {}
  for id, count in pairs(items or {}) do
    local value, _, _, link = valueOf(id)
    list[#list + 1] = { id = id, link = link or ("item " .. id), count = count, total = (value or 0) * count }
  end
  table.sort(list, function(a, b) return a.total > b.total end)
  local fit = ui.lootFit or 8
  for i = 1, fit do
    local row, e = ui.lootRows[i], list[i]
    if e and i == fit and #list > fit then
      local rest = 0
      for j = i, #list do rest = rest + list[j].total end
      row.name:SetText(string.format("|cffb8860b+ %d more|r", #list - fit + 1))
      row.value:SetText(coins(rest))
    elseif e then
      row.name:SetText(string.format("|cffb8860b%dx|r %s%s", e.count, iconOf(e.id), tostring(e.link)))
      row.value:SetText(coins(e.total))
    else
      row.name:SetText(i == 1 and "|cff808080No loot yet|r" or "")
      row.value:SetText("")
    end
  end
end

-- Is there anything worth showing right now?
local function farming()
  if inInstance and currentRun() then return true end
  if me.world and me.world.running then return true end
  local s = me.session
  return (not inInstance) and s and s.lastLeave and (now() - s.lastLeave) <= sessionGap() and true or false
end

function ui.Refresh()
  if not me then return end
  -- the splits window is a window of its own: it is kept up to date whether or not
  -- the main window is shown
  if ui.RefreshSplits then
    local ok, err = pcall(ui.RefreshSplits)
    if not ok and db then db.lastError = { t = now(), where = "splits", err = tostring(err) } end
  end
  if not ui.frame then return end
  local sample = track.setupOpen()
  if (opt.hideAll and not sample) or opt.shown == false then ui.frame:Hide() return end
  if opt.onlyFarming and not farming() and not sample then ui.frame:Hide() return end
  if not ui.frame:IsShown() then ui.frame:Show() end
  if ui.sizing then return end

  local t = now()
  local r = currentRun()
  local s = me.session
  local w = me.world
  local out = {}
  local show = opt.rows
  -- Loot still in the mail: gold per hour is too low until it is collected. Said with a
  -- small warning sign in front of the number and a tooltip on the row.
  local waiting = track.unlooted()
  if sample and not (inInstance and currentRun()) then waiting = (opt.lootFrom == "mail") and 2 or 0 end
  local waitNote = waiting > 0 and { "Loot waiting in your mailbox",
    string.format("%d %s not looted, so %s loot is not in this number yet. The game mails it to you as a Lost Item. GoldSplit counts it when you take it out of the mailbox, and gold per hour is right again from then.",
      waiting, waiting == 1 and "boss was" or "bosses were", waiting == 1 and "its" or "their") } or nil
  local function add(key, label, value)
    if key and show[key] == false then return end
    local warn = waitNote and (key == "gph" or key == "tgph") and waitNote or nil
    if warn then value = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14:0:0|t " .. tostring(value) end
    if #out < MAX_ROWS then out[#out + 1] = { label, value, warn } end
  end
  do
    local open = openRun()
    local label = (w and w.running) and "Pause" or "Start"
    if inInstance and open then
      if open.skip then label = "Start"
      elseif ui.stopArmed and t <= ui.stopArmed then label = "|cffff5555Sure?|r"
      else label = "Stop" end
    end
    ui.worldButton.Label:SetText(label)
  end
  local lootItems
  local between = (not inInstance) and s and s.lastLeave and (t - s.lastLeave) <= sessionGap()

  local total, wall, inRun, down, vend = 0, 0, 0, 0, 0
  local haveSession = s and (between or (inInstance and r))
  if haveSession then
    total = (s.coin or 0) + (s.value or 0)
    wall = t - s.t0
    inRun = s.runTime + ((r and inInstance) and (t - r.t0) or 0)
    vend = s.downVendor + ((not inInstance) and (s.gapVendor or 0) or 0)
    down = s.downVendor + s.downOther + (between and (t - s.lastLeave) or 0)
  end
  local downText = string.format("%s (%d%%)", clock(down), wall > 0 and math.floor(down / wall * 100 + 0.5) or 0)

  -- With loot coming by mail, gold per hour is the dungeon's average: everything collected
  -- so far over all the time spent there. A single session is too low until the mail is in.
  local gTotal, gWall, gCons = total, wall, (s and s.consumes) or 0
  if opt.lootFrom == "mail" and haveSession then
    local f = me.farms and me.farms[s.inst]
    local secs = f and ((f.time or 0) + (f.down or 0)) or 0
    if secs > 0 then gTotal, gWall, gCons = (f.value or 0) + (f.coin or 0), secs, f.consumes or 0 end
  end

  if sample and not (inInstance and r) then
    -- the setup window is open: a made-up run, so every row you can switch on has something to show
    local mail = opt.lootFrom == "mail"
    ui.title:SetText("Dungeon #3")
    add(nil, "Time:", clock(462))
    add("boss", "Second Boss:", clock(48))
    add("best", "Best:", clock(751))
    add("gold", "Gold:", coins(41200))
    add("items", "Items:", coins(mail and 0 or 187400))
    add("gph", "GPH:", perHour(mail and 198000 or 228600, 462))
    add("tgph", "TGPH:", perHour((mail and 198000 or 228600) - 14000, 462))
    add("priciest", "Priciest:", coins(mail and 0 or 68000))
    add("downtime", "Downtime:", "1:12 (7%)")
    add("inst", "Instances:", "3/5 (41:10)")
    add("goal", "Goal:", goalText() or "412g of 1000g")
  elseif inInstance and r then
    local rec = recordsFor(r.inst)
    local fastest
    for _, b in pairs(rec.best) do
      if not fastest or b.t < fastest then fastest = b.t end
    end
    ui.title:SetText(string.format("%s #%d", r.inst, r.n or 1))
    add(nil, "Time:", clock(t - r.t0))
    if pull and (t - pull.t0) > 1200 then pull = nil end   -- an end event that never came
    if pull then add("boss", tostring(pull.name or "Boss") .. ":", clock(t - pull.t0)) end
    -- the best run on the route being run; before routes existed, the fastest run on record
    local route = referenceRoute(r)
    add("best", "Best:", (route and route.pb and clock(route.pb.total)) or (fastest and clock(fastest)) or "-")
    add("gold", "Gold:", coins(r.coin))
    add("items", "Items:", coins(r.value))
    add("gph", "GPH:", perHour(gTotal, gWall))
    add("tgph", "TGPH:", perHour(gTotal - gCons, gWall))
    add("priciest", "Priciest:", coins(r.priciest and r.priciest.value or 0))
    add("downtime", "Downtime:", downText)
    lootItems = r.loot
  elseif inInstance then
    ui.title:SetText("Not tracked")
    add(nil, "This run is not recorded.", "")
  elseif w and w.running then
    local wt = (w.coin or 0) + (w.value or 0)
    ui.title:SetText("Open world")
    add(nil, "Time:", clock(worldElapsed()))
    add("gold", "Gold:", coins(w.coin))
    add("items", "Items:", coins(w.value))
    add("gph", "GPH:", perHour(wt, worldElapsed()))
    add("tgph", "TGPH:", perHour(wt - (w.consumes or 0), worldElapsed()))
    add("priciest", "Priciest:", coins(w.priciest and w.priciest.value or 0))
    lootItems = w.items
  elseif between then
    ui.title:SetText(s.inst)
    add(nil, "Since last run:", clock(t - s.lastLeave))
    add(nil, "At vendor:", clock(s.gapVendor or 0))
    add(nil, "Runs:", tostring(s.runs))
    add(nil, "Total:", coins(total))
    add("gph", "GPH:", perHour(gTotal, gWall))
    add("tgph", "TGPH:", perHour(gTotal - gCons, gWall))
    add("priciest", "Priciest:", coins(s.priciest and s.priciest.value or 0))
    add("downtime", "Downtime:", downText)
    lootItems = s.items
  else
    ui.title:SetText("GoldSplit")
    add(nil, "Time:", clock(w and worldElapsed() or 0))
    add("gold", "Gold:", coins(w and w.coin or 0))
    add("items", "Items:", coins(w and w.value or 0))
    add("gph", "GPH:", perHour(w and ((w.coin or 0) + (w.value or 0)) or 0, w and worldElapsed() or 0))
    add("tgph", "TGPH:", perHour(w and ((w.coin or 0) + (w.value or 0) - (w.consumes or 0)) or 0, w and worldElapsed() or 0))
    add("priciest", "Priciest:", coins(w and w.priciest and w.priciest.value or 0))
    lootItems = w and w.items
  end

  -- rows that apply everywhere: instance entries this hour, and the gold goal
  local entries, freeIn, exactCount = instanceInfo()
  local sampled = sample and not (inInstance and r)
  if not sampled and (entries > 0 or inInstance) then
    -- "~" marks a count that was partly worked out, not all of it from what the game said
    add("inst", "Instances:", string.format("%s%d/5%s", exactCount and "" or "~", entries, entries > 0 and (" (" .. clock(math.max(0, freeIn)) .. ")") or ""))
  end
  local gt = goalText()
  if gt and not sampled then add("goal", "Goal:", gt) end

  if opt.details and haveSession then
    add(nil, "Session:", string.format("%s / %d runs", coins(total), s.runs))
    add(nil, "GPH in runs:", perHour(total, inRun))
    if show.tgph then add(nil, "Consumes used:", coins(s.consumes or 0)) end
    add(nil, "Vendoring:", clock(vend))
    add(nil, "Other downtime:", clock(math.max(0, down - vend)))
  end

  for i = 1, MAX_ROWS do
    local e = out[i]
    ui.rows[i].label:SetText(e and e[1] or "")
    ui.rows[i].value:SetText(e and e[2] or "")
    local hit = ui.rows[i].hit
    if hit then hit.warn = e and e[3] or nil; hit:EnableMouse(hit.warn and true or false) end
  end
  if ui.rowCount ~= #out then
    ui.rowCount = #out
    ui.Apply()
  end
  if ui.loot:IsShown() then fillLoot(lootItems) end
end

-- Resets the player's instances. Only ever called from a click on the Reset button or
-- from /gsplit reset: GoldSplit never does it on its own. No checks of our own: the reset
-- goes to the game first and the game decides. It refuses by itself, with its own message,
-- when you are inside or do not lead your group.
function ui.ResetInstances()
  if ResetInstances then ResetInstances() end
  -- bookkeeping only, after the reset has gone out: a zone change not noticed yet
  if inInstance and not (IsInInstance()) then pcall(checkZone) end
end

-- Hides or shows every GoldSplit window at once. Each window's own Show setting is left
-- alone, so showing again brings back exactly the windows that were on.
function ui.ToggleAll(hide)
  if hide == nil then hide = not opt.hideAll end
  opt.hideAll = hide and true or nil
  if ui.menu then ui.menu:Hide() end
  say(hide and "All windows hidden. Click the addon button or type /gsplit toggle to bring them back."
    or "Windows shown again.")
  ui.Refresh()
  if ui.SyncOptions then ui.SyncOptions() end
end

local function showWindow(show)
  buildWindow()
  opt.shown = show and true or false
  if show then opt.hideAll = nil end
  if show and opt.onlyFarming and not farming() then
    say("The window is set to appear only while farming. Change that in the options (/gsplit options).")
  end
  ui.Refresh()
end

-- One driver for the once-a-second refresh, alive even while the window is hidden.
local driver = CreateFrame("Frame")
local driverAcc = 0
driver:SetScript("OnUpdate", function(_, elapsed)
  driverAcc = driverAcc + elapsed
  if driverAcc >= 1 then
    driverAcc = 0
    if me then
      local ok, err = pcall(ui.Refresh)
      if not ok and db then db.lastError = { t = now(), where = "refresh", err = tostring(err) } end
    end
  end
end)

---------------------------------------------------------------------------
-- Splits window: its own movable window, shown or hidden on its own.
---------------------------------------------------------------------------
local SPLIT_MIN_W, SPLIT_MAX_W = 180, 420

-- Lua allows 200 local names per scope. The big sections below each sit in their own
-- do-block, so their helpers do not count against the file-level limit.
do   -- splits window
local SPLIT_ROW_H, MAX_SPLIT_ROWS, SPLIT_HEAD_H, SPLIT_FOOT_H = 18, 12, 22, 22
-- speedrun view: two-line header, big timer, up to five info rows
local SR_HEAD_H, SR_TIMER_H, SR_INFO_H, SR_INFO_ROWS = 40, 40, 16, 5
local NAME_RESERVE = 104   -- room to the right of a boss name for the delta and time columns
local AUTO_MIN_W = 220

local GREY, GREEN, RED, GOLD, WHITE = "|cff808080", "|cff40d040", "|cffff5555", "|cffffd100", "|cffffffff"
local LIGHTGREEN, LIGHTRED = "|cff9ad69a", "|cffd68a8a"

local function setFont(fs, size, flags)
  if not fs.SetFont or not (GameFontHighlight and GameFontHighlight.GetFont) then return end
  local path = GameFontHighlight:GetFont()
  if path then pcall(fs.SetFont, fs, path, size, flags or "") end
end

-- n is a whole number of tenths of a second
local function tenthsOf(n)
  if n < 0 then n = 0 end
  return clock(math.floor(n / 10)) .. "." .. (n % 10)
end

local function tenths(t)
  return tenthsOf(math.floor(math.max(0, t) * 10 + 0.5))
end

-- Where the window sits. It is remembered by its top-left corner in screen units, so it
-- stays put when rows are added below and when its scale changes.
local function place(sp)
  local w = db.splitsWindow
  local scale = opt.splitsScale or opt.scale or 1
  sp:SetScale(scale)
  sp:ClearAllPoints()
  if w and w.corner and w.x and w.y then
    sp:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", w.x / scale, w.y / scale)
  elseif w and w.point then
    sp:SetPoint(w.point, UIParent, w.rel or w.point, w.x or 0, w.y or 0)
  else
    sp:SetPoint("CENTER", UIParent, "CENTER", 320, -80)
  end
  sp.placedScale = scale
end

local function pin(sp)
  local left = sp.GetLeft and sp:GetLeft()
  local top = sp.GetTop and sp:GetTop()
  local scale = (sp.GetScale and sp:GetScale()) or 1
  if type(left) == "number" and type(top) == "number" then
    db.splitsWindow = { corner = true, x = left * scale, y = top * scale }
    place(sp)
    return true
  end
  local point, _, rel, x, y = sp:GetPoint()
  db.splitsWindow = { point = point, rel = rel, x = x, y = y }
  return false
end

function ui.PlaceSplits()
  if ui.splits then
    ui.splits.pinned = nil
    place(ui.splits)
  end
end

-- Right-click menu, built from GoldSplit's own buttons: nothing of Blizzard's menus is used.
local function buildMenu()
  if ui.menu then return ui.menu end
  local m = CreateFrame("Frame", "GoldSplitMenu", UIParent)
  ui.menu = m
  m:SetFrameStrata("FULLSCREEN_DIALOG")
  m:SetClampedToScreen(true)
  m:EnableMouse(true)
  fill(m, "BACKGROUND", 0.05, 0.05, 0.06, 0.96)
  local items = {
    { function() return "Speedrun view: " .. (opt.speedrun and "on" or "off") end,
      function() opt.speedrun = not opt.speedrun end },
    { function() return "Compare: " .. (opt.compare == "best" and "best segments" or "personal best") end,
      function() opt.compare = (opt.compare == "best") and "pb" or "best" end },
    { function() return "Lock position: " .. (opt.splitsLocked and "on" or "off") end,
      function() opt.splitsLocked = not opt.splitsLocked end },
    { function() return ui.preview and "Stop preview" or "Preview" end,
      function() ui.SetPreview(not ui.preview) end },
    { function() return "Settings..." end,
      function() if openOptions then openOptions("show") end end },
    { function() return "Hide this window" end,
      function()
        opt.splitsShown = false
        ui.preview = nil
        say("Splits window hidden. /gsplit splits brings it back.")
      end },
  }
  m.buttons = {}
  for i, item in ipairs(items) do
    local b = flatButton(m, "", 196, function()
      m:Hide()
      item[2]()
      if ui.SyncOptions then ui.SyncOptions() end
    end)
    b:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -4 - (i - 1) * 22)
    b.text = item[1]
    m.buttons[i] = b
  end
  m:SetSize(204, 6 + #items * 22)
  -- closes by itself a moment after the mouse leaves it
  m:SetScript("OnUpdate", function(self, elapsed)
    if self.IsMouseOver and self:IsMouseOver() then self.away = 0 return end
    self.away = (self.away or 0) + (elapsed or 0)
    if self.away > 1.2 then self:Hide() end
  end)
  m:Hide()
  return m
end

local function showMenu()
  local m = buildMenu()
  for _, b in ipairs(m.buttons) do b.Label:SetText(b.text()) end
  m:ClearAllPoints()
  local placed = false
  if GetCursorPosition and UIParent.GetEffectiveScale then
    local ok, x, y = pcall(GetCursorPosition)
    local s = UIParent:GetEffectiveScale()
    if ok and type(x) == "number" and type(y) == "number" and type(s) == "number" and s > 0 then
      m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s - 8, y / s + 8)
      placed = true
    end
  end
  if not placed then m:SetPoint("TOPLEFT", ui.splits or UIParent, "TOPRIGHT", 2, 0) end
  m.away = 0
  m:Show()
end

local function buildSplits()
  if ui.splits then return ui.splits end
  local sp = CreateFrame("Frame", "GoldSplitSplitsFrame", UIParent)
  ui.splits = sp
  sp.timing = { on = false }
  sp:SetFrameStrata("MEDIUM")
  sp:SetClampedToScreen(true)
  sp:SetMovable(true)
  sp:EnableMouse(true)
  sp:RegisterForDrag("LeftButton")
  sp:SetScript("OnDragStart", function(self) if not opt.splitsLocked then self:StartMoving() end end)
  sp:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    self.pinned = pin(self)
  end)
  sp:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then showMenu() end
  end)
  place(sp)
  sp.Bg = fill(sp, "BACKGROUND", 0.03, 0.03, 0.03, 0.7)
  local bar = CreateFrame("Frame", nil, sp)
  sp.Bar = bar
  bar:SetPoint("TOPLEFT", sp, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", sp, "TOPRIGHT", 0, 0)
  bar:SetHeight(SPLIT_HEAD_H)
  fill(bar, "BACKGROUND", 0, 0, 0, 1)
  accentLine(bar)
  sp.Title = bar:CreateFontString(nil, "OVERLAY", FONT)
  sp.Info = bar:CreateFontString(nil, "OVERLAY", FONT)
  sp.Sub = bar:CreateFontString(nil, "OVERLAY", FONT)      -- speedrun view: the category line
  -- the bar behind the boss being worked on
  sp.Hi = sp:CreateTexture(nil, "BORDER")
  sp.Hi:SetColorTexture(0.16, 0.36, 0.78, 0.55)
  -- a thin line between the splits and the timer in the speedrun view
  sp.Rule = sp:CreateTexture(nil, "BORDER")
  sp.Rule:SetColorTexture(1, 1, 1, 0.12)
  sp.rows = {}
  for i = 1, MAX_SPLIT_ROWS do
    local name = sp:CreateFontString(nil, "OVERLAY", FONT)
    name:SetJustifyH("LEFT")
    if name.SetWordWrap then name:SetWordWrap(false) end
    local time = sp:CreateFontString(nil, "OVERLAY", FONT)
    time:SetJustifyH("RIGHT")
    local delta = sp:CreateFontString(nil, "OVERLAY", FONT)
    delta:SetJustifyH("RIGHT")
    sp.rows[i] = { name = name, time = time, delta = delta }
  end
  sp.Timer = sp:CreateFontString(nil, "OVERLAY", FONT)
  sp.Timer:SetJustifyH("RIGHT")
  setFont(sp.Timer, 28, "OUTLINE")
  sp.Banner = sp:CreateFontString(nil, "OVERLAY", FONT)   -- "NEW PB"
  sp.Banner:SetJustifyH("LEFT")
  setFont(sp.Banner, 15, "OUTLINE")
  sp.Measure = sp:CreateFontString(nil, "OVERLAY", FONT)  -- never shown: measures boss names
  sp.Measure:Hide()
  sp.info = {}
  for i = 1, SR_INFO_ROWS do
    local l = sp:CreateFontString(nil, "OVERLAY", FONT)
    l:SetJustifyH("LEFT")
    local v = sp:CreateFontString(nil, "OVERLAY", FONT)
    v:SetJustifyH("RIGHT")
    sp.info[i] = { label = l, value = v }
  end
  sp.Foot = sp:CreateFontString(nil, "OVERLAY", FONT)
  sp.Foot:SetPoint("BOTTOMLEFT", sp, "BOTTOMLEFT", 6, 6)
  sp.Foot2 = sp:CreateFontString(nil, "OVERLAY", FONT)
  sp.Foot2:SetPoint("BOTTOMRIGHT", sp, "BOTTOMRIGHT", -6, 6)
  -- The big timer follows the client's clock and is rewritten only when the tenth changes.
  -- Everything else in the window is redrawn once a second.
  sp:SetScript("OnUpdate", function(self)
    local t = self.timing
    if t.on and opt.speedrun and GetTime then
      local e = GetTime() - t.base
      local n = math.floor(e * 10)
      local late = ((t.target and e > t.target) or t.behind) and true or false
      if n ~= t.n or late ~= t.late then
        t.n, t.late = n, late
        self.Timer:SetText((t.target and (late and RED or GREEN) or WHITE) .. tenthsOf(n))
      end
    end
    if self.Banner.SetAlpha then
      if self.pulse and GetTime then
        self.Banner:SetAlpha(0.55 + 0.45 * math.abs(math.sin(GetTime() * 3.5)))
        self.pulsing = true
      elseif self.pulsing then
        self.Banner:SetAlpha(1)
        self.pulsing = nil
      end
    end
  end)
  sp:Hide()
  return sp
end

-- Which comparison the deltas are measured against: the best run on the route ("pb")
-- or the running total of best segments ("best").
local function comparison(r, ref)
  if not ref then return nil end
  if opt.compare == "best" then
    local bc = bestCum(r.inst, ref.order)
    if bc then return bc, "best" end
  end
  return ref.pb.splits, "pb"
end

-- The widest boss name in the list, in pixels. Measured only when the list changes.
local function widestName(sp, rows)
  local m = sp.Measure
  if not m or not (m.GetUnboundedStringWidth or m.GetStringWidth) then return nil end
  local key = ""
  for _, row in ipairs(rows) do key = key .. row.name .. "\n" end
  if sp.measuredKey == key then return sp.measured end
  local widest = 0
  for _, row in ipairs(rows) do
    m:SetText(row.name)
    local w = (m.GetUnboundedStringWidth and m:GetUnboundedStringWidth()) or m:GetStringWidth()
    if type(w) == "number" and w > widest then widest = w end
  end
  sp.measuredKey, sp.measured = key, widest
  return widest
end

-- Another character's run whose loop is still open. With run-out and reset time counted,
-- logging over to the alt that resets the dungeon is part of the loop, so the timer is
-- shown there too.
local function awayRun()
  if not opt.srCycle then return nil end
  local bestRun, bestOwner, bestStop
  for _, c in pairs(db.chars) do
    if c ~= me and type(c.runs) == "table" and type(c.records) == "table" then
      local r = c.runs[#c.runs]
      if type(r) == "table" and r.t0 and not r.skip and type(r.splits) == "table" and not r.splits[CYCLE]
        and #(r.bosses or {}) > 0 then
        local stop = r.t1 or r.last or r.t0
        if (now() - stop) < sessionGap() and (not bestStop or stop > bestStop) then
          bestRun, bestOwner, bestStop = r, c, stop
        end
      end
    end
  end
  return bestRun, bestOwner
end

-- Draws run r. live: the run is going on right now. Returns false when there is nothing to show.
local function render(r, live, ownerName)
  -- with run-out and reset time counted, a run keeps going outside the dungeon
  -- until the next one starts
  local looping = (not live) and opt.srCycle and r.splits and not r.splits[CYCLE] and #(r.bosses or {}) > 0
  local running = (live or looping) and true or false

  local ref, killed = referenceRoute(r)
  local cmp, cmpKind = comparison(r, ref)
  local deltas = (cmpKind == "best") and r.deltasBest or r.deltas
  local segDeltas = (cmpKind == "best") and r.segDeltaBest or r.segDelta
  local elapsed = running and runElapsed(r) or (now() - r.t0)
  local finished = (not running) or (ref ~= nil and #killed >= #ref.order)
  local rows = {}
  for _, name in ipairs(killed) do
    rows[#rows + 1] = { name = name, time = r.splits[name], delta = deltas and deltas[name],
      seg = segDeltas and segDeltas[name], gold = r.gold and r.gold[name] }
  end
  if ref and running then
    for i = #killed + 1, #ref.order do
      local row = { name = ref.order[i], time = cmp[i], pending = true }
      if i == #killed + 1 then
        row.current = true
        -- already past the comparison on the boss being worked on: show the loss growing
        local over = elapsed - cmp[i]
        if over > 0 then row.delta = over; row.seg = 1 end
      end
      rows[#rows + 1] = row
    end
  end
  -- the loop split has never been timed on this route yet: add its row by hand
  if opt.srCycle and running and r.splits and not r.splits[CYCLE] and #killed > 0
    and (not ref or ref.order[#ref.order] ~= CYCLE) then
    local bossesDone = (not ref) or #killed >= #ref.order
    rows[#rows + 1] = { name = CYCLE, pending = true, current = bossesDone }
    if bossesDone then finished = false end
  end
  local speedrun = opt.speedrun and true or false
  if #rows == 0 and not (speedrun and live) then return false end

  local sp = buildSplits()
  local scale = opt.splitsScale or opt.scale or 1
  if sp.placedScale ~= scale then place(sp) end

  -- width: the one set by hand, or wide enough for the longest boss name
  local width = opt.splitsWidth
  if not width then
    local widest = widestName(sp, rows)
    width = widest and (math.ceil(widest) + NAME_RESERVE + 12) or 240
    if width < AUTO_MIN_W then width = AUTO_MIN_W end
  end
  width = math.max(SPLIT_MIN_W, math.min(SPLIT_MAX_W, width))
  ui.splitsWidthNow = width

  local n = math.min(#rows, MAX_SPLIT_ROWS)
  local first = 1
  if #rows > MAX_SPLIT_ROWS then
    first = math.max(1, math.min(#killed - 3, #rows - MAX_SPLIT_ROWS + 1))
  end
  local showGold = speedrun and opt.srGold ~= false
  local infoRows = (track.info("prev") and 1 or 0) + (track.info("bpt") and 1 or 0) + (track.info("sob") and 1 or 0)
    + (track.info("pb") and 1 or 0) + (showGold and 1 or 0)
  local headH = speedrun and SR_HEAD_H or SPLIT_HEAD_H
  local rowsTop = headH + 4
  local timerTop = rowsTop + n * SPLIT_ROW_H + 2
  local infoTop = timerTop + SR_TIMER_H
  local height = rowsTop + n * SPLIT_ROW_H
  if speedrun then
    height = height + SR_TIMER_H + infoRows * SR_INFO_H + 8
  else
    height = height + SPLIT_FOOT_H
  end

  -- Lay the pieces out only when the shape of the window changes. The text is set every time.
  local shape = width .. ":" .. n .. ":" .. (speedrun and 1 or 0) .. ":" .. infoRows
  if sp.shape ~= shape then
    sp.shape = shape
    sp:SetSize(width, height)
    sp.Bar:SetHeight(headH)
    sp.Title:ClearAllPoints(); sp.Info:ClearAllPoints(); sp.Sub:ClearAllPoints()
    if speedrun then
      sp.Title:SetPoint("TOP", sp.Bar, "TOP", 0, -5)
      sp.Sub:SetPoint("TOP", sp.Bar, "TOP", 0, -22)
      sp.Info:SetPoint("BOTTOMRIGHT", sp.Bar, "BOTTOMRIGHT", -6, 4)
    else
      sp.Title:SetPoint("LEFT", sp.Bar, "LEFT", 6, 0)
      sp.Info:SetPoint("RIGHT", sp.Bar, "RIGHT", -6, 0)
    end
    for i = 1, MAX_SPLIT_ROWS do
      local row = sp.rows[i]
      local y = -rowsTop - (i - 1) * SPLIT_ROW_H
      row.name:ClearAllPoints(); row.time:ClearAllPoints(); row.delta:ClearAllPoints()
      row.name:SetPoint("TOPLEFT", sp, "TOPLEFT", 6, y - 2)
      row.time:SetPoint("TOPRIGHT", sp, "TOPRIGHT", -6, y - 2)
      row.delta:SetPoint("TOPRIGHT", sp, "TOPRIGHT", -54, y - 2)
      if row.name.SetWidth then row.name:SetWidth(width - NAME_RESERVE) end
    end
    sp.Timer:ClearAllPoints()
    sp.Timer:SetPoint("TOPRIGHT", sp, "TOPRIGHT", -6, -timerTop - 4)
    sp.Banner:ClearAllPoints()
    sp.Banner:SetPoint("TOPLEFT", sp, "TOPLEFT", 6, -timerTop - 6)
    if sp.Rule.ClearAllPoints then
      sp.Rule:ClearAllPoints()
      sp.Rule:SetPoint("TOPLEFT", sp, "TOPLEFT", 0, -timerTop)
      sp.Rule:SetPoint("TOPRIGHT", sp, "TOPRIGHT", 0, -timerTop)
      sp.Rule:SetHeight(1)
    end
    for i = 1, SR_INFO_ROWS do
      local row = sp.info[i]
      row.label:ClearAllPoints(); row.value:ClearAllPoints()
      row.label:SetPoint("TOPLEFT", sp, "TOPLEFT", 6, -infoTop - (i - 1) * SR_INFO_H)
      row.value:SetPoint("TOPRIGHT", sp, "TOPRIGHT", -6, -infoTop - (i - 1) * SR_INFO_H)
    end
  end
  sp.Bg:SetColorTexture(speedrun and 0.06 or 0.03, speedrun and 0.06 or 0.03, speedrun and 0.07 or 0.03, opt.alpha or 0.7)
  if speedrun then sp.Rule:Show() else sp.Rule:Hide() end

  -- header
  local rec = me.records[r.inst]
  sp.Title:SetText(tostring(r.inst or "?"))
  if speedrun then
    local list = ref and ref.order or killed
    local bosses, loop = #list, false
    if list[bosses] == CYCLE then bosses, loop = bosses - 1, true end
    if opt.srCycle and running then loop = true end
    sp.Sub:SetText(GREY .. (bosses > 0 and (bosses .. " Boss%") or "New route%") .. (loop and " + reset" or "")
      .. (cmpKind == "best" and "  vs Best Segments" or "")
      .. (r.preview and "  (preview)" or "") .. (ownerName and ("  " .. ownerName) or ""))
    sp.Info:SetText(GREY .. tostring((rec and rec.runs or 0) + ((live and not r.preview) and 1 or 0)))
    if ui.flash and ui.flash.till < now() then ui.flash = nil end
  else
    sp.Sub:SetText("")
    sp.Info:SetText(string.format("%d/%d", #killed, ref and #ref.order or #killed))
  end

  -- rows
  local hiRow
  for i = 1, MAX_SPLIT_ROWS do
    local row, e = sp.rows[i], rows[first + i - 1]
    if e and i <= n then
      local dim = e.pending and not (speedrun and e.current)
      row.name:SetText((dim and GREY or "") .. tostring(e.name))
      row.time:SetText((e.pending and GREY or "") .. (e.time and clock(e.time) or "-"))
      if e.delta then
        local colour
        if e.gold then
          colour = GOLD
        elseif speedrun and e.seg then
          -- the speedrun colours: ahead or behind overall, and whether this segment gained or lost time
          if e.delta <= 0 then colour = (e.seg <= 0) and GREEN or LIGHTGREEN
          else colour = (e.seg > 0) and RED or LIGHTRED end
        else
          colour = (e.delta <= 0) and GREEN or RED
        end
        row.delta:SetText(colour .. signed(e.delta))
      elseif e.gold then
        row.delta:SetText(GOLD .. "best")
      else
        row.delta:SetText("")
      end
      if e.current then hiRow = i end
    else
      row.name:SetText(""); row.time:SetText(""); row.delta:SetText("")
    end
  end
  if sp.Hi.ClearAllPoints then
    if speedrun and hiRow then
      if sp.hiRow ~= hiRow or sp.hiShape ~= shape then
        sp.hiRow, sp.hiShape = hiRow, shape
        sp.Hi:ClearAllPoints()
        sp.Hi:SetPoint("TOPLEFT", sp, "TOPLEFT", 0, -rowsTop - (hiRow - 1) * SPLIT_ROW_H)
        sp.Hi:SetPoint("TOPRIGHT", sp, "TOPRIGHT", 0, -rowsTop - (hiRow - 1) * SPLIT_ROW_H)
        sp.Hi:SetHeight(SPLIT_ROW_H)
      end
      sp.Hi:Show()
    else
      sp.Hi:Hide()
    end
  end

  local sob = ref and sumOfBest(r.inst, ref.order)
  local lastName = killed[#killed]
  -- "NEW PB" belongs to the route that was beaten: only while this many bosses are down
  local newPB = finished and lastName and r.newPB and (r.newPBn == nil or r.newPBn == #killed) and r.newPB or nil
  local timing = sp.timing
  if speedrun then
    sp.Foot:SetText(""); sp.Foot2:SetText("")
    local lastDelta = lastName and deltas and deltas[lastName]
    if newPB then
      sp.Banner:SetText(GOLD .. "NEW PB\n" .. GREEN .. signed(r.splits[lastName] - newPB))
      sp.pulse = (ui.pulseTill or 0) > now()
    elseif ui.flash and live and not r.preview then
      -- the loop that just closed, shown for a few seconds at the start of the next run
      sp.Banner:SetText((ui.flash.plain and WHITE or GOLD) .. ui.flash.text .. "\n"
        .. ((ui.flash.sub or ""):sub(1, 1) == "-" and GREEN or RED) .. (ui.flash.sub or ""))
      sp.pulse = (not ui.flash.plain) and (ui.pulseTill or 0) > now()
    else
      sp.Banner:SetText("")
      sp.pulse = false
    end
    if finished then
      -- stopped clock: the time at the last boss
      timing.on = false
      local final = lastName and r.splits[lastName] or (r.t1 and (r.t1 - r.t0)) or elapsed
      local colour = WHITE
      local pbDelta = lastName and r.deltas and r.deltas[lastName]
      if pbDelta and pbDelta < 0 then colour = GOLD            -- beat the personal best
      elseif lastDelta then colour = (lastDelta <= 0) and GREEN or RED end
      sp.Timer:SetText(colour .. tenths(final))
    else
      local g = GetTime and GetTime()
      if type(g) == "number" then
        timing.on = true
        timing.base = g - elapsed
        timing.target = cmp and cmp[#killed + 1] or nil
        timing.behind = (lastDelta or 0) > 0
        timing.n = nil   -- redraw on the next frame
      else
        timing.on = false
        sp.Timer:SetText(tenths(elapsed))
      end
    end
    -- info rows
    local info = {}
    local prevSeg = lastName and segDeltas and segDeltas[lastName]
    if track.info("prev") then
      info[#info + 1] = { "Previous Segment", prevSeg and (((r.gold and r.gold[lastName]) and GOLD or (prevSeg <= 0 and GREEN or RED)) .. signed(prevSeg)) or (GREY .. "-") }
    end
    local bpt
    if ref then
      local bc = bestCum(r.inst, ref.order)
      if bc then
        local done = lastName and r.splits[lastName] or 0
        local doneBest = (#killed > 0) and bc[#killed] or 0
        bpt = done + (bc[#ref.order] - doneBest)
      end
    end
    if track.info("bpt") then info[#info + 1] = { "Best Possible Time", bpt and tenths(bpt) or (GREY .. "-") } end
    if track.info("sob") then info[#info + 1] = { "Sum of Best", sob and tenths(sob) or (GREY .. "-") } end
    if track.info("pb") then info[#info + 1] = { "Personal Best", (ref and ref.pb) and tenths(ref.pb.total) or (GREY .. "-") } end
    if showGold then
      -- it is GoldSplit after all: what the run has made, and what that is per hour
      local made = (r.coin or 0) + (r.value or 0)
      local secs = r.goldSecs or (running and elapsed) or ((r.t1 or now()) - r.t0)
      info[#info + 1] = { "Run Gold", coins(made) .. ((secs >= 60 and made > 0) and (GREY .. "  " .. gold(made / secs * 3600) .. "/h") or "") }
    end
    for i = 1, SR_INFO_ROWS do
      local row, e = sp.info[i], info[i]
      row.label:SetText(e and e[1] or ""); row.value:SetText(e and e[2] or "")
    end
  else
    timing.on = false
    sp.pulse = false
    sp.Timer:SetText("")
    sp.Banner:SetText("")
    for i = 1, SR_INFO_ROWS do sp.info[i].label:SetText(""); sp.info[i].value:SetText("") end
    if ref and newPB then
      sp.Foot:SetText(GOLD .. "NEW PB " .. clock(ref.pb.total))
      sp.Foot2:SetText(GREEN .. signed(ref.pb.total - newPB))
    elseif ref then
      sp.Foot:SetText("Best " .. clock(ref.pb.total))
      sp.Foot2:SetText(sob and ("Possible " .. clock(sob)) or "")
    else
      sp.Foot:SetText(GREY .. "New route")
      sp.Foot2:SetText("")
    end
  end
  sp:Show()
  -- once it is on screen, remember it by its top-left corner
  if not sp.pinned and sp.GetLeft and not (db.splitsWindow and db.splitsWindow.corner) then
    sp.pinned = pin(sp)
  end
  return true
end

function ui.RefreshSplits()
  local function hide()
    if ui.splits then
      ui.splits.timing.on = false
      ui.splits:Hide()
    end
  end
  local setup = track.setupOpen()
  if ui.previewBySetup and not setup then ui.preview, ui.previewBySetup = nil, nil end
  if setup and ui.preview then ui.previewTill = now() + 60 end
  if not me or (opt.hideAll and not setup) or opt.splitsShown == false then return hide() end
  if ui.preview and now() > (ui.previewTill or 0) then
    ui.preview = nil
    if ui.SyncOptions then ui.SyncOptions() end
  end
  -- the live run inside the dungeon, a preview, or the run just finished while the
  -- session is still going
  local r = inInstance and currentRun() or nil
  local live = r ~= nil
  if live then ui.preview = nil end
  if not r and ui.preview then r, live = ui.preview, true end
  if not r then
    local last = me.runs[#me.runs]
    if last and last.t1 and (now() - last.t1) < sessionGap() then r = last end
  end
  if not r or r.skip then
    -- on the alt that resets the dungeon: the other character's loop, still running
    local away, owner = awayRun()
    if not away then return hide() end
    local mine = me
    me = owner                      -- the route and best times are that character's
    local ok, shown = pcall(render, away, false, owner.name)
    me = mine
    if not ok then error(shown, 0) end
    if not shown then hide() end
    return
  end
  if not render(r, live) then hide() end
end

-- Preview: the window filled with one of the player's own runs, halfway through, so it can
-- be placed and sized outside a dungeon. Ends by itself after three minutes or when a real
-- run starts.
function ui.SetPreview(on, inst, soft)
  if not on then
    ui.preview = nil
    ui.RefreshSplits()
    return
  end
  local src
  for pass = 1, 2 do
    for i = #me.runs, 1, -1 do
      local c = me.runs[i]
      if not c.skip and c.t1 and c.splits and (pass == 2 or not inst or c.inst == inst)
        and #trackedList(c.inst, c.bosses) > 0 then
        src = c
        break
      end
    end
    if src then break end
  end
  local p = { preview = true, n = 1, bosses = {}, splits = {}, coin = 0, value = 0 }
  if src then
    local list = trackedList(src.inst, src.bosses)
    local half = math.max(1, math.floor((#list + 1) / 2))
    p.inst = src.inst
    for i = 1, half do
      p.bosses[i] = list[i]
      p.splits[list[i]] = src.splits[list[i]] or 0
    end
    p.deltas, p.deltasBest, p.segDelta, p.segDeltaBest, p.gold =
      src.deltas, src.deltasBest, src.segDelta, src.segDeltaBest, src.gold
    p.coin, p.value = src.coin, src.value
    p.goldSecs = math.max(60, (src.t1 or now()) - src.t0)
    p.t0 = now() - math.floor((src.splits[list[half]] or 0) + 8)
  else
    p.inst = "Preview"
    p.bosses = { "First Boss", "Second Boss" }
    p.splits = { ["First Boss"] = 95.4, ["Second Boss"] = 251.8 }
    p.t0 = now() - 260
  end
  ui.preview, ui.previewTill = p, now() + 180
  -- "soft": the setup window's own preview, which must not change what you have switched on
  if not soft then
    opt.splitsShown = true
    opt.hideAll = nil
  end
  ui.RefreshSplits()
end

function ui.PrintRoutes(text)
  local inst
  local wanted = (text or ""):lower()
  for name, rec in pairs(me.records or {}) do
    if rec.routes and next(rec.routes) then
      if wanted ~= "" and name:lower():find(wanted, 1, true) then inst = name end
    end
  end
  if not inst then
    local r = currentRun() or me.runs[#me.runs]
    inst = r and r.inst
  end
  local rec = inst and me.records[inst]
  if not rec or not rec.routes or not next(rec.routes) then
    say("No routes yet" .. (inst and (" for " .. inst) or "") .. ". Kill a boss in a tracked dungeon run and it starts one.")
    return
  end
  local list = {}
  for _, rt in pairs(rec.routes) do if rt.pb then list[#list + 1] = rt end end
  table.sort(list, function(a, b) if a.runs ~= b.runs then return a.runs > b.runs end return #a.order > #b.order end)
  say("|cffffd100" .. inst .. "|r routes, most run first:")
  for _, rt in ipairs(list) do
    local sob = sumOfBest(inst, rt.order)
    say(string.format("  %s, %d %s: best %s%s", routeLabel(rt.order), rt.runs, rt.runs == 1 and "run" or "runs", clock(rt.pb.total),
      sob and (", possible " .. clock(sob)) or ""))
    local parts = {}
    for i, b in ipairs(rt.order) do parts[#parts + 1] = b .. " " .. clock(rt.pb.splits[i]) end
    say("    " .. table.concat(parts, ", "))
  end
end

end   -- splits window

do   -- setup page
local optionsCategory, optionsPanel
local syncers = {}

function ui.SyncOptions()
  for _, fn in ipairs(syncers) do pcall(fn) end
end

local function changed()
  if ui.frame then
    if ui.detailCheck then ui.detailCheck:SetOpen(opt.details) end
    ui.rowCount = nil
    ui.Apply()
  end
  ui.Refresh()
end

local function optCheck(parent, label, x, y, get, set)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  cb:SetSize(24, 24)
  local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  text:SetText(label)
  cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); changed() end)
  syncers[#syncers + 1] = function() cb:SetChecked(get() and true or false) end
  return cb
end

-- fmt is a format string, or a function that turns the value into text
local function optSlider(parent, label, x, y, minV, maxV, step, fmt, get, set)
  local title = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  local s = CreateFrame("Slider", nil, parent)
  s:SetOrientation("HORIZONTAL")
  s:SetSize(200, 16)
  s:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 18)
  local track = s:CreateTexture(nil, "BACKGROUND")
  track:SetPoint("LEFT", s, "LEFT", 0, 0)
  track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
  track:SetHeight(4)
  track:SetColorTexture(0.25, 0.25, 0.25, 1)
  s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  s:SetMinMaxValues(minV, maxV)
  s:SetValueStep(step)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
  local function show(v)
    local text = (type(fmt) == "function") and fmt(v) or string.format(fmt, v)
    title:SetText(label .. ": |cffffd100" .. text .. "|r")
  end
  s:SetScript("OnValueChanged", function(_, v)
    v = math.floor(v / step + 0.5) * step
    v = math.max(minV, math.min(maxV, v))
    if not s.syncing then
      set(v)
      changed()
    end
    show(v)
  end)
  syncers[#syncers + 1] = function()
    s.syncing = true
    s:SetValue(get())
    show(get())
    s.syncing = false
  end
  return s
end

local function optButton(parent, text, width, x, y, onClick)
  local b = flatButton(parent, text, width, onClick)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  return b
end

-- a titled box with a thin gold line on top
local function optCard(parent, titleText, x, y, w, h)
  local c = CreateFrame("Frame", nil, parent)
  c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  c:SetSize(w, h)
  fill(c, "BACKGROUND", 0, 0, 0, 0.35)
  local line = c:CreateTexture(nil, "BORDER")
  line:SetColorTexture(1, 0.82, 0, 0.7)
  line:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
  line:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
  line:SetHeight(1)
  local t = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
  t:SetText(titleText)
  return c
end

-- small grey explanatory text; returns the font string so a syncer can change it
local function optNote(parent, text, x, y, width)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  if fs.SetWidth then fs:SetWidth(width) end
  fs:SetJustifyH("LEFT")
  if fs.SetWordWrap then fs:SetWordWrap(true) end
  if fs.SetTextColor then fs:SetTextColor(0.62, 0.62, 0.62) end
  fs:SetText(text)
  return fs
end

-- a line of normal text that a syncer keeps up to date
local function optLine(parent, x, y, width)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  if fs.SetWidth then fs:SetWidth(width) end
  fs:SetJustifyH("LEFT")
  if fs.SetWordWrap then fs:SetWordWrap(true) end
  return fs
end

local function previewButton(parent, width, x, y)
  local b
  b = optButton(parent, "Preview", width, x, y, function()
    ui.SetPreview(not ui.preview, ui.previewInst)
    ui.SyncOptions()
  end)
  syncers[#syncers + 1] = function() b.Label:SetText(ui.preview and "Stop preview" or "Preview") end
  return b
end

local X1, X2, CW, FULL = 14, 322, 298, 606
local MAX_BOSS_CHECKS = 14
local MAX_FARM_ROWS = 12
local splitInst

local function splitDungeons()
  local list = {}
  for name, rec in pairs(me.records or {}) do
    if rec.bossList and #rec.bossList > 0 then list[#list + 1] = name end
  end
  table.sort(list)
  return list
end

---------------------------------------------------------------------------
-- Tab 1: Windows. Which windows are shown, their locks, their size.
---------------------------------------------------------------------------
local function tabWindows(pg)
  local c = optCard(pg, "Main window", X1, 0, CW, 262)
  optCheck(c, "Show", 8, -28, function() return opt.shown ~= false end, function(v) opt.shown = v; if v then opt.hideAll = nil end end)
  optCheck(c, "Lock position and size", 120, -28, function() return opt.locked end, function(v) opt.locked = v end)
  optCheck(c, "Only while farming (hide when idle)", 8, -50, function() return opt.onlyFarming end, function(v) opt.onlyFarming = v end)
  optCheck(c, "Session details rows", 8, -72, function() return opt.details end, function(v) opt.details = v end)
  optCheck(c, "Minimap button", 170, -72, function() return opt.minimapButton ~= false end, function(v) opt.minimapButton = v; ui.ApplyMinimapButton() end)
  optSlider(c, "Scale", 12, -104, 0.6, 1.6, 0.05, "%.2f", function() return opt.scale or 1 end, function(v) opt.scale = v end)
  optSlider(c, "Width", 12, -146, MIN_W, MAX_W, 5, "%d", function() return opt.width or 220 end, function(v) opt.width = v end)
  optSlider(c, "Background opacity, all windows", 12, -188, 0, 100, 5, "%d%%",
    function() return math.floor((opt.alpha or 0.7) * 100 + 0.5) end, function(v) opt.alpha = v / 100 end)
  optButton(c, "Reset position and size", 150, 12, -232, function()
    db.window = nil
    opt.height = nil
    opt.width = 220
    opt.lootWidth = nil
    if ui.frame then
      ui.frame:ClearAllPoints()
      ui.frame:SetPoint("CENTER", UIParent, "CENTER", 320, 120)
      ui.Apply()
    end
    ui.SyncOptions()
  end)
  optNote(c, "Drag the corner to set the height.", 170, -230, 120)

  c = optCard(pg, "Loot list", X2, 0, CW, 262)
  optCheck(c, "Show", 8, -28, function() return opt.lootShown end, function(v) opt.lootShown = v end)
  optNote(c, "Attached to the main window, so it moves and locks with it.", 80, -32, CW - 92)
  local sideLabel = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  sideLabel:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -62)
  local function sideText()
    sideLabel:SetText("Docked: |cffffd100" .. ((opt.lootSide == "LEFT" and "left") or (opt.lootSide == "BOTTOM" and "below") or "right") .. "|r")
  end
  syncers[#syncers + 1] = sideText
  optButton(c, "Right", 56, 110, -60, function() opt.lootSide = "RIGHT"; sideText(); changed() end)
  optButton(c, "Left", 56, 170, -60, function() opt.lootSide = "LEFT"; sideText(); changed() end)
  optButton(c, "Below", 56, 230, -60, function() opt.lootSide = "BOTTOM"; sideText(); changed() end)
  optSlider(c, "Rows when docked below", 12, -104, 3, MAX_LOOT_ROWS, 1, "%d", function() return opt.lootRows or 8 end,
    function(v) opt.lootRows = v end)
  optSlider(c, "Width", 12, -146, LOOT_MIN_W, LOOT_MAX_W, 10, "%d",
    function() return opt.lootWidth or math.floor((opt.width or 220) * ((opt.lootSide == "BOTTOM") and 1 or 1.5)) end,
    function(v) opt.lootWidth = v end)
  optButton(c, "Reset width", 120, 12, -192, function()
    opt.lootWidth = nil
    changed()
    ui.SyncOptions()
  end)

  c = optCard(pg, "Splits window", X1, -272, CW, 176)
  optCheck(c, "Show", 8, -28, function() return opt.splitsShown ~= false end, function(v) opt.splitsShown = v; if v then opt.hideAll = nil end end)
  optCheck(c, "Lock position", 120, -28, function() return opt.splitsLocked end, function(v) opt.splitsLocked = v end)
  optSlider(c, "Width", 12, -60, SPLIT_MIN_W, SPLIT_MAX_W, 10,
    function(v) return opt.splitsWidth and tostring(v) or "fits the boss names" end,
    function() return opt.splitsWidth or ui.splitsWidthNow or 240 end, function(v) opt.splitsWidth = v end)
  optSlider(c, "Scale", 12, -102, 0.6, 1.6, 0.05, "%.2f", function() return opt.splitsScale or opt.scale or 1 end,
    function(v) opt.splitsScale = v end)
  optButton(c, "Auto width", 86, 12, -146, function()
    opt.splitsWidth = nil
    changed()
    ui.SyncOptions()
  end)
  optButton(c, "Reset position", 100, 102, -146, function()
    db.splitsWindow = nil
    if ui.PlaceSplits then ui.PlaceSplits() end
  end)
  previewButton(c, 86, 206, -146)

  c = optCard(pg, "Rows in the main window", X2, -272, CW, 176)
  local rowNames = { { "best", "Best time" }, { "gold", "Gold (coin)" }, { "items", "Items (loot value)" },
    { "gph", "Gold per hour" }, { "priciest", "Priciest drop" }, { "downtime", "Downtime" },
    { "boss", "Boss fight timer" }, { "inst", "Instances this hour" }, { "goal", "Gold goal" },
    { "tgph", "TGPH (after consumes)" } }
  for i, rn in ipairs(rowNames) do
    local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
    optCheck(c, rn[2], 8 + col * 146, -28 - line * 22, function() return opt.rows[rn[1]] ~= false end,
      function(v) opt.rows[rn[1]] = v end)
  end
end

---------------------------------------------------------------------------
-- Tab 2: Speedrun. The look, what counts as the run, which bosses count.
---------------------------------------------------------------------------
local function tabSpeedrun(pg)
  local c = optCard(pg, "View", X1, 0, FULL, 108)
  optCheck(c, "Speedrun mode: big timer, attempt counter, info rows", 8, -28,
    function() return opt.speedrun end, function(v) opt.speedrun = v; if v then opt.splitsShown = true end end)
  optCheck(c, "Run gold row under the timer", 8, -50, function() return opt.srGold ~= false end, function(v) opt.srGold = v end)
  previewButton(c, 110, 484, -28)
  optNote(c, "Preview shows one of your own runs, so you can place the window in town.", 330, -52, 264)
  local cmpBtn
  cmpBtn = optButton(c, "", 250, 12, -82, function()
    opt.compare = (opt.compare == "best") and "pb" or "best"
    ui.SyncOptions()
  end)
  syncers[#syncers + 1] = function()
    cmpBtn.Label:SetText("Compare against: " .. (opt.compare == "best" and "best segments" or "personal best"))
  end
  optNote(c, "Personal best: your fastest whole run on the route. Best segments: every stretch at its fastest.", 270, -82, 324)

  c = optCard(pg, "What the timer counts", X1, -116, FULL, 84)
  optCheck(c, "Count run-out and reset time", 8, -28, function() return opt.srCycle end, function(v)
    opt.srCycle = v
    rebuildAllRoutes()
  end)
  optNote(c, "On: an extra \"" .. CYCLE .. "\" split runs from the last boss until your next run starts, also while you are on the character you reset with. Off: the run ends at the last boss. Best times are kept separately.", 12, -50, 582)

  c = optCard(pg, "Bosses that count in the run", X1, -206, FULL, 246)
  local dungeonBtn = optButton(c, "", 300, 12, -28, function()
    local list = splitDungeons()
    local at = 0
    for i, name in ipairs(list) do if name == splitInst then at = i end end
    splitInst = list[(at % math.max(1, #list)) + 1]
    ui.SyncOptions()
  end)
  -- wiping best times takes two clicks
  local forget
  forget = optButton(c, "", 270, 324, -28, function()
    if not splitInst then return end
    if not forget.armed then
      forget.armed = true
      forget.Label:SetText("|cffff5555Click again to forget them|r")
      return
    end
    forget.armed = nil
    local rec = recordsFor(splitInst)
    rec.routesFrom = now()
    rebuildRoutes(splitInst)
    say("Best times for " .. splitInst .. " forgotten. The next run starts fresh.")
    ui.SyncOptions()
  end)
  optNote(c, "Untick a boss to leave it out of the route. A boss shows up here once you have killed it.", 12, -54, 582)
  local checks = {}
  for i = 1, MAX_BOSS_CHECKS do
    local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
    local cb = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", c, "TOPLEFT", 8 + col * 296, -70 - line * 22)
    cb:SetSize(24, 24)
    local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    cb.Label = text
    cb:SetScript("OnClick", function(self)
      if splitInst and self.boss then
        setBossTracked(splitInst, self.boss, self:GetChecked() and true or false)
        changed()
        ui.SyncOptions()
      end
    end)
    checks[i] = cb
  end
  local summary = optNote(c, "", 12, -230, 582)
  syncers[#syncers + 1] = function()
    local list = splitDungeons()
    local found = false
    for _, name in ipairs(list) do if name == splitInst then found = true end end
    if not found then
      local r = currentRun() or me.runs[#me.runs]
      splitInst = nil
      for _, name in ipairs(list) do if r and name == r.inst then splitInst = name end end
      splitInst = splitInst or list[1]
    end
    ui.previewInst = splitInst
    forget.armed = nil
    forget.Label:SetText("Forget this dungeon's best times")
    dungeonBtn.Label:SetText(splitInst and ("Dungeon: " .. splitInst .. (#list > 1 and "  (click for next)" or "")) or "No dungeon bosses recorded yet")
    local rec = splitInst and me.records[splitInst]
    local bosses = (rec and rec.bossList) or {}
    for i, cb in ipairs(checks) do
      local b = bosses[i]
      cb.boss = b
      if b then
        cb.Label:SetText(b)
        cb:SetChecked(not ignored(splitInst, b))
        cb:Show()
      else
        cb:Hide()
      end
    end
    -- the route run most often, in one line
    local text = ""
    if rec and rec.routes then
      local top
      for _, rt in pairs(rec.routes) do
        if rt.pb and (not top or rt.runs > top.runs or (rt.runs == top.runs and #rt.order > #top.order)) then top = rt end
      end
      if top then
        local sob = sumOfBest(splitInst, top.order)
        text = string.format("Most-run route: %s, %d %s, best %s%s.", routeLabel(top.order), top.runs,
          top.runs == 1 and "run" or "runs", clock(top.pb.total), sob and (", possible " .. clock(sob)) or "")
      end
    end
    if #bosses > MAX_BOSS_CHECKS then
      text = text .. string.format(" %d more bosses are not listed here.", #bosses - MAX_BOSS_CHECKS)
    end
    summary:SetText(text)
  end
end

---------------------------------------------------------------------------
-- Tab 3: Tracking. When runs are recorded, chat and sound, gold goal, raid list.
---------------------------------------------------------------------------
local function tabTracking(pg)
  local c = optCard(pg, "Dungeon runs", X1, 0, CW, 190)
  optCheck(c, "Ask before tracking a dungeon run", 8, -28, function() return opt.ask ~= false end, function(v) opt.ask = v end)
  optButton(c, "Ask again for every dungeon", 220, 12, -58, function() db.autoTrack = {}; say("I will ask for every dungeon again.") end)
  optSlider(c, "New session after a break of (minutes)", 12, -92, 5, 60, 5, "%d", function() return opt.sessionGap or 15 end,
    function(v) opt.sessionGap = v end)
  optNote(c, "A longer break also ends a loop split.", 12, -134, CW - 24)
  optCheck(c, "Warn at the limit of 5 instances an hour", 8, -158, function() return opt.capWarn ~= false end, function(v) opt.capWarn = v end)

  c = optCard(pg, "Chat, sound and tooltips", X2, 0, CW, 190)
  optCheck(c, "Boss splits in chat", 8, -28, function() return opt.chatSplits ~= false end, function(v) opt.chatSplits = v end)
  optCheck(c, "Run summary in chat", 8, -50, function() return opt.chatRuns ~= false end, function(v) opt.chatRuns = v end)
  optCheck(c, "Chime on a new personal best", 8, -72, function() return opt.pbSound ~= false end, function(v) opt.pbSound = v end)
  optCheck(c, "Sound when a cooldown is ready", 8, -94, function() return opt.sound ~= false end, function(v) opt.sound = v end)
  optCheck(c, "Tooltips on the main window buttons", 8, -116, function() return opt.tips ~= false end, function(v) opt.tips = v end)

  c = optCard(pg, "Gold goal", X1, -200, CW, 132)
  local status = optLine(c, 12, -30, CW - 24)
  local label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  label:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -78)
  label:SetText("Goal in gold:")
  local box = CreateFrame("EditBox", nil, c, "InputBoxTemplate")
  box:SetSize(64, 20)
  box:SetPoint("TOPLEFT", c, "TOPLEFT", 106, -74)
  if box.SetAutoFocus then box:SetAutoFocus(false) end
  if box.SetNumeric then box:SetNumeric(true) end
  if box.SetMaxLetters then box:SetMaxLetters(6) end
  local function setGoal()
    local amount = tonumber(box:GetText() or "")
    if box.ClearFocus then box:ClearFocus() end
    if amount and amount > 0 then
      -- keep the goal's name, if it has one
      ui.report.goal(amount .. ((db.goal and db.goal.name) and (" " .. db.goal.name) or ""))
    end
    ui.SyncOptions()
  end
  box:SetScript("OnEnterPressed", setGoal)
  box:SetScript("OnEscapePressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
  optButton(c, "Set", 50, 180, -74, setGoal)
  optButton(c, "Clear", 50, 236, -74, function() ui.report.goal("off"); ui.SyncOptions() end)
  optNote(c, "Counts the gold on all your characters. Name it with /gsplit goal 300 Dawn Armor.", 12, -102, CW - 24)
  syncers[#syncers + 1] = function()
    local g = db.goal
    if not g or not g.amount then
      status:SetText("No goal set.")
      return
    end
    local have, rate = accountGold(), goalRate()
    local left = g.amount - have
    local text = string.format("%s of %dg%s.", coins(have), math.floor(g.amount / 10000), g.name and (" for " .. g.name) or "")
    if left <= 0 then
      text = text .. " |cff00ff00Reached.|r"
    elseif rate then
      text = text .. string.format(" About %.1f hours at %s/h.", left / rate, gold(rate))
    end
    status:SetText(text)
    if box.SetText and not (box.HasFocus and box:HasFocus()) then box:SetText(tostring(math.floor(g.amount / 10000))) end
  end

  c = optCard(pg, "Raid checklist", X2, -200, CW, 132)
  local raidStatus = optLine(c, 12, -30, CW - 24)
  optButton(c, "Print the checklist to chat", 220, 12, -74, function() ui.report.raid(""); ui.SyncOptions() end)
  optNote(c, "What you bring to a raid, counted across your characters' bags and banks. Build the list with /gsplit raid add and /gsplit raid remove.", 12, -102, CW - 24)
  syncers[#syncers + 1] = function()
    local rc = me.raidCheck
    if not db.raid or #db.raid == 0 then
      raidStatus:SetText(db.legacyRaid and "Not checked yet on this character." or "The list is empty.")
    elseif rc and rc.total then
      raidStatus:SetText(string.format("Last check: %d of %d ready, about %s missing.", rc.ready or 0, rc.total, coins(rc.cost or 0)))
    else
      raidStatus:SetText("Not checked yet on this character.")
    end
  end

  c = optCard(pg, "Data", X1, -342, FULL, 104)
  local prices = optLine(c, 12, -30, FULL - 24)
  optCheck(c, "Record character details for outside tools", 8, -50, function() return opt.export end, function(v) opt.export = v end)
  optNote(c, "Gear, stats, professions, recipes, trainer lists and a detailed event log, written to the saved-variables file. GoldSplit itself does not need them. Off by default.", 12, -76, 380)
  -- deleting takes two clicks
  local wipe
  wipe = optButton(c, "", 190, 404, -52, function()
    if not wipe.armed then
      wipe.armed = true
      wipe.Label:SetText("|cffff5555Click again to delete|r")
      return
    end
    wipe.armed = nil
    ui.report.clearExport()
    say("Recorded character details deleted. Runs, farms, best times and settings are untouched.")
    ui.SyncOptions()
  end)
  syncers[#syncers + 1] = function()
    wipe.armed = nil
    wipe.Label:SetText("Delete recorded details")
    local src = ui.report.prices()
    prices:SetText("Item prices: " .. (src and ("|cffffd100" .. src .. "|r") or "|cffff5555vendor price only|r. Install TradeSkillMaster or Auctionator for market prices."))
  end
end

---------------------------------------------------------------------------
-- Tab 4: Farms. Every place farmed, ranked by the player's own gold per hour.
---------------------------------------------------------------------------
local function tabFarms(pg)
  local c = optCard(pg, "Your farms, best first", X1, 0, FULL, 330)
  local COLS = { 344, 414, 464, 522, 580 }   -- right edges of the number columns
  local heads = { "Net / hour", "Time", "Runs", "Deaths", "Repairs" }
  local head = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  head:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -32)
  head:SetText("|cff9e9e9eFarm|r")
  for i, text in ipairs(heads) do
    local h = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    h:SetPoint("TOPRIGHT", c, "TOPLEFT", 12 + COLS[i], -32)
    h:SetJustifyH("RIGHT")
    h:SetText("|cff9e9e9e" .. text .. "|r")
  end
  local rows = {}
  for i = 1, MAX_FARM_ROWS do
    local row = CreateFrame("Button", nil, c)
    row:SetSize(582, 20)
    row:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -50 - (i - 1) * 22)
    local hl = fill(row, "HIGHLIGHT", 1, 0.82, 0, 0.12)
    if hl.SetBlendMode then hl:SetBlendMode("ADD") end
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetPoint("LEFT", row, "LEFT", 4, 0)
    if name.SetWidth then name:SetWidth(262) end
    name:SetJustifyH("LEFT")
    if name.SetWordWrap then name:SetWordWrap(false) end
    row.Name = name
    row.cells = {}
    for k = 1, #COLS do
      local cell = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      cell:SetPoint("RIGHT", row, "LEFT", COLS[k], 0)
      cell:SetJustifyH("RIGHT")
      row.cells[k] = cell
    end
    row:SetScript("OnClick", function(self)
      if self.key then ui.report.drops(self.key) end
    end)
    rows[i] = row
  end
  local empty = optNote(c, "", 16, -56, 560)
  optNote(pg, "Net is auction value plus coin, minus repairs, per hour of run time and downtime. Click a farm to print its drop rates in chat.", X1, -340, 480)
  optButton(pg, "Refresh", 90, X1 + FULL - 90, -338, function() ui.SyncOptions() end)
  syncers[#syncers + 1] = function()
    creditWorld()
    local list = {}
    for key, f in pairs(me.farms or {}) do
      if farmSeconds(f) >= 60 then list[#list + 1] = { key = key, f = f, rate = farmRate(f) or 0 } end
    end
    table.sort(list, function(a, b) return a.rate > b.rate end)
    empty:SetText(#list == 0 and "Nothing measured yet. Run a tracked dungeon, or press Start on the main window in the open world." or "")
    for i, row in ipairs(rows) do
      local e = list[i]
      row.key = e and e.key or nil
      if e then
        local f = e.f
        row.Name:SetText((i == 1 and "|cffffd100" or "") .. e.key .. (i == 1 and "|r" or "")
          .. (f.kind == "world" and " |cff808080(open world)|r" or ""))
        row.cells[1]:SetText(coins(e.rate))
        row.cells[2]:SetText(clock(farmSeconds(f)))
        row.cells[3]:SetText(tostring(f.sessions or 0))
        row.cells[4]:SetText((f.deaths or 0) > 0 and ("|cffff5555" .. f.deaths .. "|r") or "0")
        row.cells[5]:SetText((f.repair or 0) > 0 and coins(f.repair) or "|cff808080-|r")
        row:Show()
      else
        row:Hide()
      end
    end
  end
end

---------------------------------------------------------------------------
-- Tab 5: Selling. The offer at a vendor to sell what the dungeon runs dropped.
---------------------------------------------------------------------------
local function tabSelling(pg)
  local c = optCard(pg, "Dungeon loot at a vendor", X1, 0, FULL, 196)
  optCheck(c, "Offer to sell my dungeon loot when I open a vendor", 8, -28, function() return track.sellOn() end, function(v) opt.sell = v end)
  optNote(c, "GoldSplit lists what it would sell and waits for your click on Sell. Nothing is sold without it.", 36, -54, FULL - 60)
  optSlider(c, "Sell items up to", 12, -88, 0, 4, 1, function(v) return track.sellQuality(v) end,
    function() return track.sellMax() end, function(v) opt.sellMax = v end)
  optCheck(c, "Keep what the auction house pays more for", 8, -132, function() return opt.sellKeepAH ~= false end, function(v) opt.sellKeepAH = v end)
  local src = optNote(c, "", 36, -158, FULL - 60)
  syncers[#syncers + 1] = function()
    src:SetText(ui.report.prices() and "Prices come from the same addon as your gold per hour."
      or "No price addon is installed, so green and better items that can be traded are kept too.")
  end

  c = optCard(pg, "Never sold", X1, -206, FULL, 150)
  optNote(c, "Potions, food and arrows. Anything you did not pick up in a tracked dungeon run. A stack that holds more than your runs gave you. Items with no vendor price.", 12, -30, FULL - 24)
  local kept = optLine(c, 12, -76, FULL - 24)
  optNote(c, "Click an item in the sell window to keep it, now and next time.", 12, -96, FULL - 24)
  optButton(c, "Offer my kept items again", 220, 12, -118, function()
    db.sellKeep = nil
    ui.SyncOptions()
  end)
  syncers[#syncers + 1] = function()
    local n = track.sellKept()
    kept:SetText(n == 0 and "You have not marked any item to keep." or string.format("%d %s marked to keep.", n, n == 1 and "item is" or "items are"))
  end
  optNote(pg, "/gsplit sell opens the offer at a vendor, also when the tick box above is off.", X1, -366, FULL)
end

---------------------------------------------------------------------------
-- Tab 6: Help. The slash commands in one place.
---------------------------------------------------------------------------
local function tabHelp(pg)
  local c = optCard(pg, "Commands", X1, 0, FULL, 400)
  local cmds = {
    { "/gsplit", "status and the last error, if there was one" },
    { "/gsplit options", "open this window (also the gear button)" },
    { "/gsplit setup", "the first-time setup: windows, loot, rows, selling" },
    { "/gsplit sell", "at a vendor: offer to sell your dungeon loot" },
    { "/gsplit toggle", "hide or show every window at once (also the addon button)" },
    { "/gsplit reset", "reset your instances (also the Reset button)" },
    { "/gsplit show, hide", "the main window" },
    { "/gsplit lock, lock splits", "lock the main window or the splits window" },
    { "/gsplit splits", "show or hide the splits window" },
    { "/gsplit speedrun", "speedrun view on or off" },
    { "/gsplit compare", "personal best or best segments" },
    { "/gsplit preview", "show the splits window with one of your runs" },
    { "/gsplit routes", "your routes and best splits" },
    { "/gsplit farms", "every place farmed, with your gold per hour" },
    { "/gsplit drops <farm>", "drop rates" },
    { "/gsplit runs, best", "recent runs and best times" },
    { "/gsplit raid", "raid checklist: add, remove, clear" },
    { "/gsplit goal <gold> <name>", "set a gold goal" },
    { "/gsplit track, untrack <item>", "remind you when an item is off cooldown" },
  }
  for i, e in ipairs(cmds) do
    local k = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    k:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -10 - i * 20)
    k:SetText("|cffffd100" .. e[1] .. "|r")
    local d = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    d:SetPoint("TOPLEFT", c, "TOPLEFT", 230, -10 - i * 20)
    d:SetText(e[2])
  end
  optNote(pg, "Right-click the splits window for a quick menu. GoldSplit never buys, moves or casts anything. It sells loot only when you click Sell at a vendor, and it only resets your instances when you click Reset. Data is saved on /reload or logout.", X1, -408, FULL)
end

-- The page itself is one frame. It is shown inside GoldSplit's own setup window, and
-- also inside Esc > Options > AddOns; whichever is opened borrows it.
local content
local CONTENT_W, CONTENT_H = 634, 524

local function buildContent()
  if content then return end
  local p = CreateFrame("Frame", "GoldSplitSetupContent", UIParent)
  content = p
  p:SetSize(CONTENT_W, CONTENT_H)
  p:Hide()

  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", p, "TOPLEFT", 14, -14)
  title:SetText("GoldSplit")
  local ver = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ver:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
  ver:SetText("|cff808080v" .. VERSION .. "  -  farm tracking and speedrun splits|r")
  -- on every tab: all windows off or on at once (the addon button does the same)
  local allBtn
  allBtn = flatButton(p, "", 170, function() ui.ToggleAll() end)
  allBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -14, -12)
  syncers[#syncers + 1] = function()
    allBtn.Label:SetText(opt.hideAll and "|cffffd100Show all windows|r" or "Hide all windows")
  end

  -- tabs
  local TAB_W, TAB_GAP, TOP = 97, 4, -72
  local tabNames = { "Windows", "Speedrun", "Tracking", "Farms", "Selling", "Help" }
  local builders = { tabWindows, tabSpeedrun, tabTracking, tabFarms, tabSelling, tabHelp }
  local pages, tabs = {}, {}
  local function showTab(i)
    if type(i) ~= "number" or not pages[i] then i = 1 end
    opt.setupTab = i
    for n, page in ipairs(pages) do
      if n == i then page:Show() else page:Hide() end
      tabs[n].Label:SetText((n == i and "|cffffd100" or "|cffb0b0b0") .. tabNames[n] .. "|r")
      if tabs[n].Under.Show then
        if n == i then tabs[n].Under:Show() else tabs[n].Under:Hide() end
      end
    end
    ui.SyncOptions()
  end
  for i, name in ipairs(tabNames) do
    local tab = flatButton(p, name, TAB_W, function() showTab(i) end)
    tab:SetPoint("TOPLEFT", p, "TOPLEFT", 14 + (i - 1) * (TAB_W + TAB_GAP), -42)
    local under = tab:CreateTexture(nil, "OVERLAY")
    under:SetColorTexture(1, 0.82, 0, 1)
    under:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
    under:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
    under:SetHeight(2)
    tab.Under = under
    tabs[i] = tab
    local page = CreateFrame("Frame", nil, p)
    page:SetPoint("TOPLEFT", p, "TOPLEFT", 0, TOP)
    page:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    pages[i] = page
    -- each tab is built on its own: if one fails, the others are still there
    local ok, err = pcall(builders[i], page)
    if not ok and db then db.lastError = { t = now(), where = "setup tab " .. name, err = tostring(err) } end
  end
  p.ShowTab = showTab
end

local function attachContent(holder, x, y)
  buildContent()
  if content.SetParent then content:SetParent(holder) end
  content:ClearAllPoints()
  content:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y)
  content:Show()
  content.ShowTab(opt.setupTab or 1)
end

-- Esc > Options > AddOns > GoldSplit: an empty page that borrows the content when shown.
local function buildOptions()
  if optionsPanel then return end
  local p = CreateFrame("Frame", "GoldSplitOptionsPanel", UIParent)
  optionsPanel = p
  p.name = "GoldSplit"
  -- the game's options window may call these on a page; every setting here applies at once
  p.OnCommit = function() end
  p.OnDefault = function() end
  p.OnRefresh = function() end
  p:Hide()
  p:SetScript("OnShow", function()
    if ui.setup and ui.setup:IsShown() then ui.setup:Hide() end
    attachContent(p, 0, 0)
  end)
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    optionsCategory = Settings.RegisterCanvasLayoutCategory(p, p.name)
    Settings.RegisterAddOnCategory(optionsCategory)
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(p)
  end
end
ui.BuildOptions = buildOptions

-- GoldSplit's own setup window: the gear button and /gsplit setup open this one.
local function buildSetup()
  if ui.setup then return ui.setup end
  local w = CreateFrame("Frame", "GoldSplitSetupFrame", UIParent)
  ui.setup = w
  w:SetSize(CONTENT_W + 8, CONTENT_H + TITLE_H + 8)
  w:SetFrameStrata("DIALOG")
  w:SetClampedToScreen(true)
  w:SetMovable(true)
  w:EnableMouse(true)
  local s = db.setupWindow
  if s and s.point then
    w:SetPoint(s.point, UIParent, s.rel or s.point, s.x or 0, s.y or 0)
  else
    w:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
  end
  fill(w, "BACKGROUND", 0.03, 0.03, 0.03, 0.94)
  local bar = CreateFrame("Frame", nil, w)
  bar:SetPoint("TOPLEFT", w, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", w, "TOPRIGHT", 0, 0)
  bar:SetHeight(TITLE_H)
  fill(bar, "BACKGROUND", 0, 0, 0, 1)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() w:StartMoving() end)
  bar:SetScript("OnDragStop", function()
    w:StopMovingOrSizing()
    local point, _, rel, x, y = w:GetPoint()
    db.setupWindow = { point = point, rel = rel, x = x, y = y }
  end)
  local title = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  title:SetPoint("CENTER", bar, "CENTER", 0, 0)
  title:SetText("GoldSplit settings")
  accentLine(bar)
  local close = barButton(bar, "close")
  close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -5, -5)
  close:SetScript("OnClick", function() w:Hide() end)
  w:Hide()
  return w
end

openOptions = function(where)
  if where == "blizzard" then
    buildOptions()
    if ui.setup then ui.setup:Hide() end
    if Settings and Settings.OpenToCategory and optionsCategory then
      local ok = pcall(Settings.OpenToCategory, optionsCategory:GetID())
      if not ok then pcall(Settings.OpenToCategory, optionsPanel.name) end
    elseif InterfaceOptionsFrame_OpenToCategory then
      InterfaceOptionsFrame_OpenToCategory(optionsPanel)
      InterfaceOptionsFrame_OpenToCategory(optionsPanel)
    else
      say("Options are under Esc > Options > AddOns > GoldSplit.")
    end
    return
  end
  local w = buildSetup()
  if w:IsShown() and where ~= "show" then
    w:Hide()
  else
    attachContent(w, 4, -(TITLE_H + 4))
    w:Show()
  end
end

end   -- setup page

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local f = CreateFrame("Frame")
local handlers = {}

function handlers.PLAYER_LOGIN()
  GoldSplitDB = GoldSplitDB or {}
  db = GoldSplitDB
  local existing = db.version ~= nil                 -- there is a save from an earlier login
  local updated = existing and db.version ~= VERSION
  local legacy = existing and not db.since11         -- that save is from before 1.1
  db.since11 = true
  if db.version ~= VERSION then db.lastError = nil end   -- an error from an older version is no longer news
  db.version = VERSION
  db.chars = db.chars or {}
  db.tracked = db.tracked or {}
  db.bosses = db.bosses or {}
  db.autoTrack = db.autoTrack or {}
  db.opt = db.opt or {}
  opt = db.opt
  if opt.shown == nil then opt.shown = true end
  if opt.lootShown == nil then opt.lootShown = true end
  opt.lootSide = opt.lootSide or "RIGHT"
  opt.rows = opt.rows or {}
  if opt.rows.tgph == nil then opt.rows.tgph = false end   -- TGPH is something you switch on
  opt.width = opt.width or 220
  opt.scale = opt.scale or 1
  opt.alpha = opt.alpha or 0.7
  opt.lootRows = opt.lootRows or 8
  opt.lootRowsCustom = nil
  opt.sessionGap = opt.sessionGap or 15
  -- The character export is off unless asked for. A save from before 1.1 was recording
  -- already and keeps doing so, and keeps the checklist it started with.
  if opt.export == nil then opt.export = legacy and true or false end
  if legacy and db.raid == nil then db.legacyRaid = true end
  for id, name in pairs(DEFAULT_BOSSES) do
    if db.bosses[id] == nil then db.bosses[id] = name end
  end
  -- Forever characters have a first name and a surname, and one auction house per ruleset
  -- instead of per realm, so the key is built the way TSM builds it: "First Surname - PvP".
  local first, surname = UnitName("player")
  local name = first
  if type(surname) == "string" and surname ~= "" then
    local sep = Constants and Constants.CharacterNameSeparatorConsts
      and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
    name = first .. sep .. surname
  end
  local realm = GetRealmName()
  if C_GameRules and C_GameRules.IsGameRuleActive and Enum and Enum.GameRule then
    local function rule(r) return r ~= nil and safe(C_GameRules.IsGameRuleActive, r) end
    local rp, pvp = rule(Enum.GameRule.RPRuleset), rule(Enum.GameRule.PvPRuleset)
    if rule(Enum.GameRule.HardcoreRuleset) then realm = "Hardcore"
    elseif rp and pvp then realm = "Roleplay PvP"
    elseif rp then realm = "Roleplay"
    elseif pvp then realm = "PvP"
    elseif realm == nil or realm == "" then realm = "Normal" end
  end
  if realm == nil or realm == "" then realm = "?" end
  charKey = name .. " - " .. realm
  local class = select(2, UnitClass("player"))
  -- data saved by versions before 0.6.3 sat under the first name alone
  local oldKey = first .. " - "
  local old = db.chars[oldKey]
  if old and not db.chars[charKey] and old.class == class then
    db.chars[charKey] = old
    db.chars[oldKey] = nil
  end
  db.chars[charKey] = db.chars[charKey] or {}
  me = db.chars[charKey]
  me.name, me.realm = name, realm
  me.class = class
  me.faction = UnitFactionGroup("player")
  me.events = me.events or {}
  me.goldLog = me.goldLog or {}
  me.runs = me.runs or {}
  me.recipes = me.recipes or {}
  me.cooldowns = me.cooldowns or {}
  me.notes = me.notes or {}
  me.records = me.records or {}
  if me.unsold == nil then pcall(track.seedUnsold) end
  pcall(migrateRoutes)
  if me.world and me.world.running then
    -- the stopwatch does not run while logged out
    me.world.running = false
  end
  me.lastLogin = now()
  lastMoney = GetMoney()
  snapMoney("login")
  later("first", 4, function()
    -- every step on its own, so one that fails cannot stop the windows from being built
    local steps = { snapGear, snapStats, snapProfessions, track.syncBags, readCooldowns, checkZone,
      buildWindow, ui.BuildOptions, ui.Refresh, function() ui.ApplyMinimapButton() end }
    -- versions before 1.1.1 logged every zone-in as a new instance: mark this hour's repeats
    table.insert(steps, 6, function()   -- before the zone check, which may log a new entry
      local ev, cut, lastEnter = me.events, now() - 3600, {}
      local first = #ev + 1
      while first > 1 and type(ev[first - 1]) == "table" and (ev[first - 1][1] or 0) >= cut do first = first - 1 end
      for i = first, #ev do
        local e = ev[i]
        if e[2] == "enter" and e[3] then
          local p = lastEnter[e[3]]
          if p and e[5] == nil and not resetBetween(p + 1, e[1], e[3]) then e[5] = "same" end
          lastEnter[e[3]] = e[1]
        end
      end
    end)
    -- versions before 1.1.8 did not note when an instance was left. Fill that in for the
    -- last few hours from the saved runs, once, so the hourly count is right straight away.
    table.insert(steps, 7, function()
      if me.since118 then return end
      me.since118 = true
      local ev, cut = me.events, now() - 4 * 3600
      local owner   -- the entry that began the instance the events being walked belong to
      local byStart = {}
      for _, r in ipairs(me.runs) do if r.t0 and r.t1 and r.t0 >= cut then byStart[r.t0] = r.t1 end end
      for i = 1, #ev do
        local e = ev[i]
        if type(e) == "table" and e[2] == "enter" and (e[1] or 0) >= cut then
          if e[5] ~= "same" then owner = e end
          local out = byStart[e[1]]
          if owner and out and (owner[6] or 0) < out then owner[6] = out end
        end
      end
    end)
    for i, step in ipairs(steps) do
      local ok, err = pcall(step)
      if not ok then db.lastError = { t = now(), where = "login step " .. i, err = tostring(err) } end
    end
    if (instanceInfo()) >= 5 then ui.capped = true end
  end)
  C_Timer.After(9, function()
    pcall(checkReminders, true)
    pcall(track.setupDue)
    if updated then
      say("Updated to v" .. VERSION .. ". The gear button or /gsplit options opens the settings, /gsplit setup the first-time setup. Right-click the splits window for its menu.")
    elseif not existing then
      say("v" .. VERSION .. " is on. Walk into a dungeon and it asks whether to time the run. |cffffd100/gsplit options|r has everything else.")
    end
    if not db.priceHint and not priceSource() then
      db.priceHint = true
      say("No auction addon found, so loot is valued at vendor price. With TradeSkillMaster or Auctionator installed, their market prices are used.")
    end
  end)
  C_Timer.NewTicker(30, function()
    pcall(readCooldowns)
    pcall(checkReminders, false)
    pcall(closeStale)
    pcall(creditWorld)
    -- at the 5-an-hour instance limit: say so once a slot is free again
    if ui.capped then
      local n, _, exact = instanceInfo()
      if n < 5 then
        ui.capped, ui.capSaid = nil, nil
        if exact and opt.capWarn ~= false and not inInstance then
          pcall(announce, string.format("An instance slot is free again (%d of 5 used this hour).", n))
        end
      end
    end
  end)
end

function handlers.PLAYER_LOGOUT()
  if not me then return end
  -- The client can already report 0 copper while logging out. Every real change was
  -- recorded when it happened, so only accept a non-zero reading here.
  local m = GetMoney()
  if m and m > 0 then
    me.money = m
    me.moneyAt = now()
  end
  me.lastLogout = now()
  if inInstance then stampInstance() end   -- logged out inside: last seen in it now
  local r = currentRun()
  if r then r.last = now() end
  -- the stopwatch does not run while logged out: bank what it has
  local w = me.world
  if w and w.running then
    w.elapsed = (w.elapsed or 0) + (now() - (w.since or now()))
    w.running = false
  end
  creditWorld()
end

-- A window that was opened is not always reported closed. On Forever the mailbox stays "open"
-- after you walk away, and while it did, looted coin was filed as mail and left out of the run.
-- So a window is also taken as closed when the game's newer "interaction ended" event says so,
-- when a fight starts, and after a loading screen.
function track.closeWindows(why)
  local was = state.mail or state.ah or state.trade or state.bank or state.trainer or (why ~= "combat" and state.merchant)
  state.mail, state.ah, state.trade, state.bank, state.trainer = false, false, false, false, false
  if why ~= "combat" then state.merchant = false end
  if was then track.bagsQuiet(2) end
end
function handlers.PLAYER_REGEN_DISABLED() track.closeWindows("combat") end
function handlers.PLAYER_INTERACTION_MANAGER_FRAME_HIDE(kind)
  local T = Enum and Enum.PlayerInteractionType
  if type(T) ~= "table" or kind == nil then return end
  if kind == T.MailInfo then state.mail = false; track.bagsQuiet()
  elseif kind == T.Auctioneer then state.ah = false; track.bagsQuiet()
  elseif kind == T.Banker then state.bank = false; track.bagsQuiet()
  elseif kind == T.TradePartner then state.trade = false; track.bagsQuiet()
  elseif kind == T.Trainer then state.trainer = false end
end
function handlers.PLAYER_ENTERING_WORLD() track.closeWindows("zone"); later("zone", 1.5, checkZone) end
function handlers.ZONE_CHANGED_NEW_AREA() later("zone", 1.5, checkZone) end
function handlers.PLAYER_MONEY() onMoney() end
function handlers.CHAT_MSG_LOOT(msg)
  if type(msg) ~= "string" then return end
  local ok = pcall(onLoot, msg)
  if not ok and me then me.lootMissed = (me.lootMissed or 0) + 1 end
end
function handlers.PLAYER_EQUIPMENT_CHANGED() later("gear", 2, function() snapGear(); snapStats() end) end
function handlers.BAG_UPDATE_DELAYED() later("bags", 2, track.bagsChanged) end
function handlers.BAG_UPDATE_COOLDOWN() later("cds", 1, readCooldowns) end
function handlers.SKILL_LINES_CHANGED() later("prof", 2, snapProfessions) end
function handlers.TRADE_SKILL_SHOW() later("recipes", 1, scanRecipes) end
function handlers.TRADE_SKILL_LIST_UPDATE() later("recipes", 1, scanRecipes) end
function handlers.BANKFRAME_OPENED() state.bank = true; later("bank", 1, snapBank) end
function handlers.BANKFRAME_CLOSED() state.bank = false; track.bagsQuiet() end
function handlers.PLAYERBANKSLOTS_CHANGED() later("bank", 1, snapBank) end
function handlers.TRAINER_SHOW() state.trainer = true; later("trainer", 1, scanTrainer) end
function handlers.TRAINER_UPDATE() later("trainer", 1, scanTrainer) end
function handlers.TRAINER_CLOSED() state.trainer = false end
function handlers.MERCHANT_SHOW()
  state.merchant = true
  merchantSince = now()
  merchantRepair = tonumber((safe(GetRepairAllCost))) or 0
  later("sell", 0.3, track.sellOffer)
end

-- every loot window is one corpse looted or one skin taken
function handlers.LOOT_OPENED()
  local b, key, kind = activeBucket()
  if not b then return end
  b.loots = (b.loots or 0) + 1
  if kind == "world" then farmAdd(key, kind, b.tag, "loots", 1) end
end

function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = plainNumber(spellID)   -- in a fight the client may hand over a number that cannot be used
  if not spellID then return end
  local isSkin = SKINNING_IDS[spellID]
  if not isSkin then
    -- an unknown rank: compare its name with the name of a known rank, in the client's language
    local function nameOf(spell) return (C_Spell and safe(C_Spell.GetSpellName, spell)) or safe(GetSpellInfo, spell) end
    local name, skinning = nameOf(spellID), nameOf(8613)
    isSkin = (name ~= nil and name == skinning)
  end
  if not isSkin then return end
  lastSkinAt = now()
  local b, key, kind = activeBucket()
  if not b then return end
  b.skins = (b.skins or 0) + 1
  if kind == "world" then farmAdd(key, kind, b.tag, "skins", 1) end
end

function handlers.PLAYER_DEAD()
  logEvent("death", me.lastFarm)
  local b, key, kind = activeBucket()
  if not b then return end
  b.deaths = (b.deaths or 0) + 1
  if kind == "world" then farmAdd(key, kind, b.tag, "deaths", 1) end
end
function handlers.MERCHANT_CLOSED()
  state.merchant = false
  track.sellClose()
  track.bagsQuiet()
  local s = me.session
  if merchantSince and s and s.lastLeave and not inInstance then
    s.gapVendor = (s.gapVendor or 0) + (now() - merchantSince)
  end
  merchantSince = nil
end
function handlers.MAIL_SHOW() state.mail = true; track.mailReset() end
function handlers.MAIL_CLOSED() state.mail = false; track.mailReset(); track.bagsQuiet() end
function handlers.MAIL_INBOX_UPDATE() track.mailChanged() end
function handlers.AUCTION_HOUSE_SHOW() state.ah = true end
function handlers.AUCTION_HOUSE_CLOSED() state.ah = false; track.bagsQuiet() end
function handlers.TRADE_SHOW() state.trade = true end
function handlers.TRADE_CLOSED() state.trade = false; track.bagsQuiet() end

-- pull start, so a boss fight can be timed from pull to kill or wipe
local pullAt = {}
function handlers.ENCOUNTER_START(id, name)
  pullAt[id or 0] = now()
  pull = { name = name, t0 = now() }
  logEvent("pull", name, id)
end

function handlers.ENCOUNTER_END(id, name, _, _, success)
  local t0 = pullAt[id or 0]
  pullAt[id or 0] = nil
  pull = nil
  local fight = t0 and (now() - t0) or nil
  logEvent("boss", name, id, success, fight)
  local won = (success == 1 or success == true)
  local bestFight
  if fight and name and won then
    local r = currentRun()
    local rec = r and recordsFor(r.inst)
    if rec then
      rec.kills = rec.kills or {}
      bestFight = rec.kills[name]
      if not bestFight or fight < bestFight then rec.kills[name] = fight end
    end
  end
  -- the split and the fight time go to chat as one line
  if won then pcall(track.bossKilled); bossDown(name, fight, bestFight) end
end

local resetPattern
-- An instance reset counts when the game says so in its "has been reset" message. The reset
-- command itself proves nothing: with no instance to reset it does nothing and says nothing.
-- It is only remembered so that a message the addon is not allowed to read, arriving right
-- after the command, can still be taken as the reset.
local lastResetSeen = 0
local function noteReset(inst, silent)
  if not me then return end
  if now() - lastResetSeen < 5 then return end
  lastResetSeen = now()
  local last = me.runs[#me.runs]
  -- "msg": the game's own reset line was read, and it named the dungeon
  logEvent("reset", inst or (last and last.inst) or "?", (inst and not silent) and "msg" or nil)
  if last then last.resetAfter = now() end
  me.resets = nil
  -- the same count as the Instances row in the window
  local n, freeIn, exact = instanceInfo()
  local what = (inst or (last and last.inst) or "Instances") .. " reset" .. (silent and " (the game sent no message)" or "") .. "."
  if exact then
    what = what .. string.format(" Instances this hour: %d of 5%s.", n, (n >= 5 and freeIn > 0) and (", next slot in " .. clock(freeIn)) or "")
  end
  say(what)
end

-- The newest dungeon entry on the account that no reset has followed: the instance a reset
-- would act on. Nil when there is nothing to reset.
local function unresetEntry()
  local newest
  for _, c in pairs(db.chars) do
    local ev = c.events
    if type(ev) == "table" then
      for i = #ev, math.max(1, #ev - 3000), -1 do
        local e = ev[i]
        if type(e) == "table" and e[2] == "enter" then
          if not newest or e[1] > newest[1] then newest = e end
          break
        end
      end
    end
  end
  if newest and (now() - newest[1]) <= 4 * 3600 and not resetBetween(newest[1] + 1, now(), newest[3]) then
    return newest
  end
end

-- The game sometimes resets without saying so. A reset command given outside a dungeon,
-- with an instance waiting to be reset, that the game neither confirmed nor refused within
-- two seconds, is taken as a reset. Pressing it again changes nothing: by then there is
-- nothing left to reset.
local function resetCommanded()
  ui.resetClick = now()
  local click = ui.resetClick
  if not (C_Timer and C_Timer.After) then return end
  C_Timer.After(2, function()
    if not me or ui.resetClick ~= click or inInstance or (IsInInstance()) then return end
    if lastResetSeen >= click or (ui.resetFailed or 0) >= click then return end
    local e = unresetEntry()
    if e then noteReset(e[3], true) end
  end)
end

local function matches(msg, global)
  local text = _G[global]
  if type(text) ~= "string" then return false end
  local pattern = "^" .. text:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
  local ok, hit = pcall(string.match, msg, pattern)
  return ok and hit ~= nil
end

-- The game refusing an entry: "You have entered too many instances recently."
local function noteCapped()
  if db.capAt and (now() - db.capAt) < 20 then return end
  local _, freeIn, exact = instanceInfo()
  db.capAt = now()
  -- treated as full until the next slot GoldSplit knows of frees; ten minutes if it knows none
  db.capUntil = now() + (freeIn > 0 and freeIn or 600)
  ui.capped = true
  say("|cffff5555The game says you are at the instance limit.|r " ..
    ((exact and freeIn > 0) and ("By GoldSplit's count the next slot frees in " .. clock(freeIn) .. ".") or "GoldSplit cannot tell when the next slot frees."))
  if ui.Refresh then ui.Refresh() end
end

function handlers.UI_ERROR_MESSAGE(_, msg)
  if matches(msg, "TRANSFER_ABORT_TOO_MANY_INSTANCES") then noteCapped() end
end

function handlers.CHAT_MSG_SYSTEM(msg)
  if matches(msg, "TRANSFER_ABORT_TOO_MANY_INSTANCES") then noteCapped() return end
  for _, g in ipairs({ "INSTANCE_RESET_FAILED", "INSTANCE_RESET_FAILED_OFFLINE", "INSTANCE_RESET_FAILED_ZONING" }) do
    if matches(msg, g) then
      ui.resetFailed = now()
      -- a refusal right after the button or /gsplit reset: say whose "no" it was
      if ui.resetClick and (now() - ui.resetClick) <= 3 then
        logEvent("resettry", "refused")
        say("|cffff5555The game did not reset your instances.|r Its reason is in the line above.")
      end
      return
    end
  end
  if not INSTANCE_RESET_SUCCESS then return end
  if not resetPattern then
    resetPattern = "^" .. INSTANCE_RESET_SUCCESS:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
  end
  -- the client can hand addons text they are not allowed to read
  local ok, inst = pcall(string.match, msg, resetPattern)
  if ok and inst then
    noteReset(inst)
  elseif not ok and ui.resetClick and (now() - ui.resetClick) <= 3 then
    noteReset(nil)   -- unreadable message straight after the reset command
  end
end

if hooksecurefunc and ResetInstances then
  hooksecurefunc("ResetInstances", resetCommanded)
end

f:SetScript("OnEvent", function(_, event, ...)
  local h = handlers[event]
  if not h then return end
  if event ~= "PLAYER_LOGIN" and not me then return end
  local ok, err = pcall(h, ...)
  if not ok and GoldSplitDB then
    GoldSplitDB.lastError = { t = now(), where = event, err = tostring(err) }
  end
end)

for event in pairs(handlers) do
  if event == "UNIT_SPELLCAST_SUCCEEDED" and f.RegisterUnitEvent then
    -- the player's casts only, not every unit's in range
    if not pcall(f.RegisterUnitEvent, f, event, "player") then pcall(f.RegisterEvent, f, event) end
  else
    pcall(f.RegisterEvent, f, event)
  end
end

---------------------------------------------------------------------------
-- Reports: farms, drop rates, raid checklist. All of it is printed to chat and
-- kept in the saved data; nothing is bought, sold or moved.
---------------------------------------------------------------------------
do   -- reports
local function findFarm(text)
  local farms = me.farms or {}
  if not text or text == "" then return me.lastFarm, me.lastFarm and farms[me.lastFarm] end
  text = text:lower()
  local hit
  for key in pairs(farms) do
    if key:lower() == text then return key, farms[key] end
    if key:lower():find(text, 1, true) then hit = hit or key end
  end
  return hit, hit and farms[hit]
end

local function printFarms()
  local list = {}
  for key, f in pairs(me.farms or {}) do
    if farmSeconds(f) >= 60 then list[#list + 1] = { key = key, f = f, rate = farmRate(f) or 0 } end
  end
  if #list == 0 then
    say("No farms measured yet. Run a dungeon, or press Start on the window in the open world.")
    return
  end
  table.sort(list, function(a, b) return a.rate > b.rate end)
  say("Your farms, best first. Net = auction value + coin - repairs, per hour of run time and downtime.")
  for _, e in ipairs(list) do
    local f = e.f
    say(string.format("|cffffd100%s|r: %s/h net. %s in %s%s. Auction %s, vendor %s, coin %s. %d %s, %d deaths%s.",
      e.key, gold(e.rate), money(farmNet(f)), clock(f.time or 0),
      (f.down or 0) > 0 and (" + " .. clock(f.down) .. " down") or "",
      gold(f.value), gold(f.vend), gold(f.coin), f.sessions or 0, f.kind == "dungeon" and "runs" or "sessions",
      f.deaths or 0, (f.repair or 0) > 0 and (", repairs " .. gold(f.repair)) or ""))
    local n = 0
    for _ in pairs(f.tags or {}) do n = n + 1 end
    if n > 1 then
      for tag, tg in pairs(f.tags) do
        local sec = (tg.time or 0) + (tg.down or 0)
        if sec >= 60 then
          say(string.format("    %s: %s/h over %s", tag, gold(((tg.value or 0) + (tg.coin or 0)) / sec * 3600), clock(sec)))
        end
      end
    end
  end
end

local function printDrops(text)
  local key, f = findFarm(text)
  if not f then
    say("No farm found" .. ((text and text ~= "") and (" matching '" .. text .. "'") or "") .. ". Try /gsplit farms.")
    return
  end
  local skins = f.skins or 0
  local kills = math.max(0, (f.loots or 0) - skins)
  say(string.format("|cffffd100%s|r: %d corpses looted, %d skins.", key, kills, skins))
  local list = {}
  for id, n in pairs(f.items or {}) do
    local value, _, _, link = valueOf(id)
    list[#list + 1] = { id = id, n = n, value = value or 0, link = link }
  end
  table.sort(list, function(a, b) return a.n * a.value > b.n * b.value end)
  for i = 1, math.min(12, #list) do
    local e = list[i]
    local sk = (f.skinItems and f.skinItems[e.id]) or 0
    local kl = e.n - sk
    local parts = {}
    if sk > 0 and skins > 0 then parts[#parts + 1] = string.format("%d in %d skins (%.1f%%)", sk, skins, sk / skins * 100) end
    if kl > 0 and kills > 0 then parts[#parts + 1] = string.format("%d in %d corpses (%.1f%%)", kl, kills, kl / kills * 100) end
    if #parts == 0 then parts[1] = tostring(e.n) end
    say(string.format("  %s: %s, %s each", tostring(e.link or ("item " .. e.id)), table.concat(parts, ", "), money(e.value)))
  end
  if #list == 0 then say("  No loot recorded there yet.") end
end

-- The checklist starts empty. Saves from before 1.1 started with this list, and it is
-- kept for those saves only.
local LEGACY_RAID = {
  { id = 274274, qty = 1, name = "Flask of Natural Aggression" },
  { id = 274387, qty = 1200, name = "Swiftfeather Arrow" },
  { id = 13452, qty = 3, name = "Elixir of the Mongoose" },
  { id = 250341, qty = 3, name = "Greater Mageblood Elixir" },
  { id = 250335, qty = 3, name = "Elixir of Greater Fortitude" },
  { id = 250943, qty = 6, name = "Major Frenzy Potion" },
  { id = 13444, qty = 5, name = "Major Mana Potion" },
  { id = 12662, qty = 3, name = "Demonic Rune", alt = 20520 },
  { id = 20747, qty = 6, name = "Lesser Mana Oil" },
  { id = 250072, qty = 6, name = "Swiftstrike Steak" },
  { id = 10646, qty = 5, name = "Goblin Sapper Charge" },
  { id = 8412, qty = 1, name = "Ground Scorpok Assay" },
}

local function raidList()
  if not db.raid then
    db.raid = {}
    if db.legacyRaid then
      for i, e in ipairs(LEGACY_RAID) do db.raid[i] = { id = e.id, qty = e.qty, name = e.name, alt = e.alt } end
    end
    db.legacyRaid = nil
  end
  return db.raid
end

-- how many of an item the account holds: bags and bank here, saved bags and bank elsewhere
local function owned(id)
  if not id then return 0 end
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  local n = tonumber((safe(f, id, true))) or 0
  for key, c in pairs(db.chars) do
    if key ~= charKey and sameRealm(c) then
      n = n + ((c.bags and c.bags.items and c.bags.items[id]) or 0)
      n = n + ((c.bank and c.bank.items and c.bank.items[id]) or 0)
    end
  end
  return n
end

local function buyPrice(id)
  if TSM_API and TSM_API.GetCustomPriceValue then
    local v = safe(TSM_API.GetCustomPriceValue, "dbminbuyout", "i:" .. id)
    if v then return v end
  end
  return marketValue(id)
end

local function raidCheck(quiet)
  local list = raidList()
  if #list == 0 then
    say("The checklist is empty. Add what you bring to a raid: /gsplit raid add, then shift-click the item, then the amount. For example /gsplit raid add [Major Mana Potion] 5.")
    return
  end
  local ready, cost, unpriced = 0, 0, 0
  for _, e in ipairs(list) do
    local have = owned(e.id) + owned(e.alt)
    local name = itemInfo(e.id) or e.name or ("item " .. e.id)
    if have >= e.qty then
      ready = ready + 1
      if not quiet then say(string.format("  |cff00ff00ok|r  %s %d/%d", name, have, e.qty)) end
    else
      local miss = e.qty - have
      local price = buyPrice(e.id) or (e.alt and buyPrice(e.alt))
      if price then cost = cost + price * miss else unpriced = unpriced + 1 end
      if not quiet then
        say(string.format("  |cffff5555--|r  %s %d/%d, missing %d%s", name, have, e.qty, miss,
          price and (" = " .. money(price * miss)) or " (not on the auction house)"))
      end
    end
  end
  me.raidCheck = { t = now(), ready = ready, total = #list, cost = cost, unpriced = unpriced }
  say(string.format("Raid ready: %d of %d. Missing items cost about %s%s.", ready, #list, money(cost),
    unpriced > 0 and string.format(", plus %d with no auction price", unpriced) or ""))
end

local function parseItem(text)
  return tonumber((text or ""):match("item:(%d+)")) or tonumber((text or ""):match("^(%d+)"))
end

local function raidCommand(rest)
  local sub, arg = (rest or ""):match("^(%S*)%s*(.-)$")
  sub = (sub or ""):lower()
  local list = raidList()
  if sub == "add" then
    local id = parseItem(arg)
    local qty = tonumber(arg:match("(%d+)%s*$"))
    if arg:match("^%d+$") then qty = nil end
    if not id then say("Use /gsplit raid add <item link or ID> <amount>.") return end
    qty = qty or 1
    for _, e in ipairs(list) do
      if e.id == id then e.qty = qty; say("Raid list: " .. (itemInfo(id) or e.name or id) .. " set to " .. qty .. ".") return end
    end
    list[#list + 1] = { id = id, qty = qty, name = itemInfo(id) }
    say("Raid list: added " .. tostring(itemInfo(id) or ("item " .. id)) .. " x" .. qty .. ".")
  elseif sub == "remove" then
    local id = parseItem(arg)
    for i, e in ipairs(list) do
      if e.id == id then table.remove(list, i); say("Raid list: removed " .. tostring(itemInfo(id) or e.name or id) .. ".") return end
    end
    say("That item is not on the raid list.")
  elseif sub == "reset" or sub == "clear" then
    db.raid = {}
    db.legacyRaid = nil
    say("Checklist emptied.")
  else
    raidCheck(false)
  end
end

local function goalCommand(rest)
  rest = rest or ""
  if rest:lower() == "off" or rest:lower() == "clear" then
    db.goal = nil
    say("Gold goal cleared.")
  else
    local amount, name = rest:match("^(%d+)%s*(.-)$")
    amount = tonumber(amount)
    if amount and amount > 0 then
      db.goal = { amount = amount * 10000, name = (name ~= "" and name) or nil, set = now() }
      say(string.format("Gold goal: %dg%s. You have %s across the account.", amount,
        db.goal.name and (" for " .. db.goal.name) or "", money(accountGold())))
    elseif db.goal then
      local rate = goalRate()
      say(string.format("Gold goal%s: %s of %dg%s.", db.goal.name and (" (" .. db.goal.name .. ")") or "", money(accountGold()),
        math.floor(db.goal.amount / 10000), rate and (", at " .. gold(rate) .. "/h") or ""))
    else
      say("Use /gsplit goal <gold> <name>, for example /gsplit goal 300 Dawn Armor. /gsplit goal off clears it.")
    end
  end
  if ui.Refresh then ui.Refresh() end
end

-- Removes what the character export wrote, on every character. Runs, farms, best
-- times and settings are not touched.
local function clearExport()
  for _, c in pairs(db.chars) do
    c.gear, c.gearAt, c.stats, c.statsAt, c.professions, c.professionsAt, c.trainer = nil, nil, nil, nil, nil, nil, nil
    c.recipes, c.goldLog, c.notes = {}, {}, {}
    local keep = {}
    for _, e in ipairs(c.events or {}) do
      if type(e) == "table" and (e[2] == "enter" or e[2] == "reset") then keep[#keep + 1] = e end
    end
    c.events = keep
  end
end

ui.report = { farms = printFarms, drops = printDrops, raid = raidCommand, goal = goalCommand,
  clearExport = clearExport, prices = priceSource }
end   -- reports

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------
SLASH_GOLDSPLIT1 = "/gsplit"
SLASH_GOLDSPLIT2 = "/goldsplit"
---------------------------------------------------------------------------
-- First-time setup: a window of its own, six screens. It opens at login until it is
-- finished or dismissed, and /gsplit setup opens it again. Each step starts on what is
-- set now, so clicking through changes nothing. While it is open both windows show a
-- sample (see track.setupOpen), so every choice can be seen at once.
---------------------------------------------------------------------------
do
  local W, H = 600, 470
  local pages, repaint = { at = 1, foot = {} }, {}
  local K = { views = { overview = "Gold window", speedrun = "Split timer", both = "Both" },
    rows = { "best", "gold", "items", "gph", "tgph", "priciest", "downtime", "boss", "inst", "goal" },
    steps = { "Windows", "Loot", "Rows", "Selling" }, short = { overview = "Gold", speedrun = "Timer", both = "Both" } }
  local LAST = #K.steps + 2   -- the welcome screen, one screen a step, the summary

  local function view()
    if opt.shown == false and opt.splitsShown ~= false then return "speedrun" end
    if opt.splitsShown == false then return "overview" end
    return "both"
  end
  local function setView(v)
    opt.hideAll = nil
    if v == "overview" then opt.shown, opt.splitsShown = true, false
    elseif v == "speedrun" then opt.shown, opt.splitsShown, opt.speedrun = false, true, true
    else opt.shown, opt.splitsShown = true, true end
  end

  -- a choice was made: redraw both windows, every tick box, and this window
  local function apply()
    ui.rowCount = nil
    if ui.frame and ui.Apply then pcall(ui.Apply) end
    if ui.Refresh then ui.Refresh() end
    if ui.RefreshSplits then ui.RefreshSplits() end
    if ui.SyncOptions then ui.SyncOptions() end
    for _, fn in ipairs(repaint) do pcall(fn) end
  end

  local function label(parent, font, text, x, y, width, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetJustifyH("LEFT")
    if width then
      if fs.SetWidth then fs:SetWidth(width) end
      if fs.SetWordWrap then fs:SetWordWrap(true) end
    end
    if r and fs.SetTextColor then fs:SetTextColor(r, g, b) end
    fs:SetText(text)
    return fs
  end
  -- a one-pixel frame around something; returns a function that colours it
  local function border(f)
    local t = {}
    for i = 1, 4 do t[i] = f:CreateTexture(nil, "BORDER") end
    t[1]:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); t[1]:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); t[1]:SetHeight(1)
    t[2]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); t[2]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0); t[2]:SetHeight(1)
    t[3]:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); t[3]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); t[3]:SetSize(1, 1)
    t[4]:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); t[4]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0); t[4]:SetSize(1, 1)
    return function(r, g, b, a) for i = 1, 4 do t[i]:SetColorTexture(r, g, b, a) end end
  end
  local function panel(parent, x, y, w, h)
    local c = CreateFrame("Frame", nil, parent)
    c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    c:SetSize(w, h)
    fill(c, "BACKGROUND", 0, 0, 0, 0.45)
    return c
  end
  -- a panel with a thin gold line and a title, and a tick box that redraws everything
  local function titled(parent, title, x, y, w, h)
    local c = panel(parent, x, y, w, h)
    local line = c:CreateTexture(nil, "BORDER")
    line:SetColorTexture(1, 0.82, 0, 0.7)
    line:SetPoint("TOPLEFT", c, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
    line:SetHeight(1)
    label(c, "GameFontNormal", title, 10, -8)
    return c
  end
  local function check(parent, text, x, y, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    cb:SetSize(24, 24)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    fs:SetText(text)
    cb.Label, cb.plain = fs, text
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); apply() end)
    repaint[#repaint + 1] = function() cb:SetChecked(get() and true or false) end
    return cb
  end
  local function bigButton(parent, text, x, y, w, h, primary, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetSize(w, h)
    if primary then
      fill(b, "BACKGROUND", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    else
      fill(b, "BACKGROUND", 0.11, 0.11, 0.13, 1)
      border(b)(0.26, 0.27, 0.30, 1)
    end
    fill(b, "HIGHLIGHT", 1, 1, 1, primary and 0.18 or 0.07)
    local fs = b:CreateFontString(nil, "OVERLAY", primary and "GameFontNormalLarge" or "GameFontHighlight")
    fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    fs:SetText(primary and ("|cff1a1a1a" .. text .. "|r") or text)
    b.Label, b.plain = fs, text
    b:SetScript("OnClick", function() onClick() end)
    return b
  end
  -- one answer to a question: an icon of the game's own, a title and a line or two
  local function card(parent, x, y, w, h, icon, title, text, isOn, pick)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetSize(w, h)
    local bg = fill(b, "BACKGROUND", 0.11, 0.11, 0.13, 1)
    fill(b, "HIGHLIGHT", 1, 1, 1, 0.05)
    local edge = border(b)
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetSize(30, 30)
    ic:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -12)
    ic:SetTexture(icon)
    if ic.SetTexCoord then ic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    local t = label(b, "GameFontNormalLarge", title, 12, -52)
    label(b, "GameFontHighlightSmall", text, 12, -76, w - 24, 0.78, 0.78, 0.78)
    b.Label, b.plain = t, title
    b:SetScript("OnClick", function() pick(); apply() end)
    repaint[#repaint + 1] = function()
      local on = isOn()
      b.on = on
      bg:SetColorTexture(on and 0.17 or 0.11, on and 0.14 or 0.11, on and 0.06 or 0.13, 1)
      edge(on and ACCENT[1] or 0.26, on and ACCENT[2] or 0.27, on and ACCENT[3] or 0.30, 1)
      t:SetText((on and "|cffffd100" or "|cffe6e6e6") .. title .. "|r")
    end
    return b
  end
  -- one of a row of small choices; lit while isOn() says so
  local function pill(parent, text, x, y, w, isOn, pick)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetSize(w, 22)
    local bg = fill(b, "BACKGROUND", 0.11, 0.11, 0.13, 1)
    fill(b, "HIGHLIGHT", 1, 1, 1, 0.07)
    local edge = border(b)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    fs:SetText(text)
    b.Label, b.plain = fs, (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    b:SetScript("OnClick", function() pick(); apply() end)
    repaint[#repaint + 1] = function()
      local on = isOn()
      b.on = on
      bg:SetColorTexture(on and 0.17 or 0.11, on and 0.14 or 0.11, on and 0.06 or 0.13, 1)
      edge(on and ACCENT[1] or 0.26, on and ACCENT[2] or 0.27, on and ACCENT[3] or 0.30, 1)
    end
    return b
  end
  local function stepper(parent, cur)
    for i, name in ipairs(K.steps) do
      local c = CreateFrame("Frame", nil, parent)
      c:SetPoint("TOPLEFT", parent, "TOPLEFT", 20 + (i - 1) * 142, -14)
      c:SetSize(134, 26)
      fill(c, "BACKGROUND", i == cur and 0.17 or 0.05, i == cur and 0.14 or 0.05, i == cur and 0.06 or 0.06, 1)
      if i == cur then border(c)(ACCENT[1], ACCENT[2], ACCENT[3], 1) end
      local fs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", c, "LEFT", 8, 0)
      fs:SetText((i == cur and "|cffffd100" or (i < cur and "|cff40d973" or "|cff9a9a9a")) .. i .. "  " .. name .. "|r")
      if i < cur then
        local v = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        v:SetPoint("RIGHT", c, "RIGHT", -8, 0)
        repaint[#repaint + 1] = function()
          local text
          if i == 1 then
            text = K.short[view()]
          elseif i == 2 then
            text = opt.lootFrom == "mail" and "By mail" or "From mobs"
          else
            local n = 0
            for _, key in ipairs(K.rows) do if opt.rows[key] ~= false then n = n + 1 end end
            text = n .. " rows"
          end
          v:SetText("|cff40d973" .. text .. "|r")
        end
      end
    end
  end
  local function question(parent, text, sub)
    label(parent, "GameFontNormalHuge", "|cfff0f0f0" .. text .. "|r", 20, -54)
    label(parent, "GameFontHighlightSmall", sub, 20, -86, W - 40, 0.64, 0.64, 0.64)
  end

  local function close()
    if ui.wizard then ui.wizard:Hide() end
    if ui.Refresh then ui.Refresh() end
    if ui.RefreshSplits then ui.RefreshSplits() end
  end
  local function flag(value, text)
    db.welcome = value
    close()
    say(text)
  end
  local showPage

  local builders = {}
  builders[1] = function(p)
    label(p, "GameFontNormalHuge", "|cffffd100Welcome to GoldSplit|r", 24, -26)
    label(p, "GameFontHighlight", "Gold per hour for your farms, and a split timer for your dungeon runs. Four short questions set it up, and you watch the result in your windows as you answer.", 24, -60, W - 48)
    local box = panel(p, 24, -112, W - 48, 82)
    local lines = { { "Gold window", "What the run has made, your gold per hour, instances this hour." },
      { "Split timer", "Every boss against your best run, speedrun style." },
      { "Farms", "Every place you farm, ranked by your own gold per hour." } }
    for i, l in ipairs(lines) do
      label(box, "GameFontNormal", l[1], 12, -10 - (i - 1) * 22)
      label(box, "GameFontHighlightSmall", l[2], 110, -11 - (i - 1) * 22, W - 48 - 122, 0.84, 0.84, 0.84)
    end
    bigButton(p, "Start setup  -  about a minute", 24, -208, W - 48, 36, true, function() showPage(2) end)
    bigButton(p, "I am already set up", 24, -254, (W - 58) / 2, 28, false, function()
      flag("done", "Setup marked as complete. /gsplit setup opens it whenever you want.")
    end)
    bigButton(p, "Don't show this again", 24 + (W - 58) / 2 + 10, -254, (W - 58) / 2, 28, false, function()
      flag("never", "Setup will not open by itself again. /gsplit setup opens it whenever you want.")
    end)
    label(p, "GameFontHighlightSmall", "This window opens when you log in until you finish it or pick one of the two buttons above. Closing it with the X only puts it off until next time. /gsplit setup opens it whenever you want.", 24, -404, W - 48, 0.64, 0.64, 0.64)
  end
  builders[2] = function(p)
    stepper(p, 1)
    question(p, "What do you want to see?", "Pick what you came for. The other window is a click away later.")
    local w = 180
    card(p, 20, -116, w, 150, "Interface\\Icons\\INV_Misc_Coin_01", "Gold overview", "One small window: what the run has made and your gold per hour.",
      function() return view() == "overview" end, function() setView("overview") end)
    card(p, 20 + w + 10, -116, w, 150, "Interface\\Icons\\INV_Misc_PocketWatch_01", "Speedrun splits", "A timer with a split for every boss, against your best run.",
      function() return view() == "speedrun" end, function() setView("speedrun") end)
    card(p, 20 + (w + 10) * 2, -116, w, 150, "Interface\\Icons\\INV_Misc_Book_09", "Both", "The gold window and the split timer, side by side.",
      function() return view() == "both" end, function() setView("both") end)
    local hint = panel(p, 20, -280, W - 40, 30)
    label(hint, "GameFontHighlightSmall", "Not sure? Take Both. You can hide either window from its own menu.", 10, -9, W - 60, 0.84, 0.84, 0.84)
  end
  builders[3] = function(p)
    stepper(p, 2)
    question(p, "Where does your loot come from?", "It decides how gold per hour is worked out.")
    local w = 275
    card(p, 20, -116, w, 160, "Interface\\Icons\\INV_Misc_Bag_08", "I loot the mobs", "You pick up what drops. Loot counts the moment it is in your bags, and gold per hour is live.",
      function() return opt.lootFrom ~= "mail" end, function() opt.lootFrom = nil end)
    card(p, 20 + w + 10, -116, w, 160, "Interface\\Icons\\INV_Letter_15", "It comes by mail", "You leave boss loot and collect the Lost Item mail later. Gold per hour is your average for the dungeon and catches up when you empty the mailbox.",
      function() return opt.lootFrom == "mail" end, function() opt.lootFrom = "mail" end)
    local hint = panel(p, 20, -290, W - 40, 42)
    label(hint, "GameFontHighlightSmall", "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14:0:0|t  While loot is waiting in the mail, gold per hour carries this sign. See it in your gold window.", 10, -8, W - 60, 0.84, 0.84, 0.84)
  end
  builders[4] = function(p)
    stepper(p, 3)
    question(p, "Which rows do you want?", "Switch off what you never look at. A row leaves the window the moment you untick it.")
    local c = titled(p, "Gold window", 20, -116, 275, 150)
    local names = { best = "Best time", gold = "Gold", items = "Items", gph = "Gold per hour", tgph = "TGPH", priciest = "Priciest drop",
      downtime = "Downtime", boss = "Boss timer", inst = "Instances", goal = "Gold goal" }
    for i, key in ipairs(K.rows) do
      local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
      check(c, names[key], 8 + col * 132, -28 - line * 22, function() return opt.rows[key] ~= false end, function(v) opt.rows[key] = v end)
    end
    c = titled(p, "Under the split timer", 305, -116, 275, 172)
    check(c, "Speedrun look: big timer", 8, -28, function() return opt.speedrun and true or false end, function(v)
      opt.speedrun = v
    end)
    local info = { { "prev", "Previous Segment" }, { "bpt", "Best Possible Time" }, { "sob", "Sum of Best" }, { "pb", "Personal Best" } }
    for i, e in ipairs(info) do
      check(c, e[2], 8, -28 - i * 22, function() return track.info(e[1]) end, function(v)
        opt.srInfo = opt.srInfo or {}
        opt.srInfo[e[1]] = v
        if ui.RefreshSplits then ui.RefreshSplits() end
      end)
    end
    check(c, "Run Gold", 8, -28 - 5 * 22, function() return opt.srGold ~= false end, function(v)
      opt.srGold = v
    end)
    local hint = panel(p, 20, -300, W - 40, 44)
    label(hint, "GameFontHighlightSmall", "TGPH is gold per hour after the potions, food and arrows you used. The rows under the timer belong to the speedrun look.", 10, -8, W - 60, 0.84, 0.84, 0.84)
  end
  builders[5] = function(p)
    stepper(p, 4)
    question(p, "Sell your dungeon loot at a vendor?", "GoldSplit knows what you picked up in your runs. It always asks first: nothing is sold without your click.")
    local w = 275
    card(p, 20, -116, w, 124, "Interface\\Icons\\INV_Misc_Coin_02", "Yes, offer it", "Open a vendor after a run and GoldSplit lists your loot with a Sell button. One click for the lot.",
      function() return track.sellOn() end, function() opt.sell = nil end)
    card(p, 20 + w + 10, -116, w, 124, "Interface\\Icons\\INV_Misc_Bag_10", "No, I sell it myself", "GoldSplit stays out of your bags. /gsplit sell still opens the offer when you want it.",
      function() return not track.sellOn() end, function() opt.sell = false end)
    local c = titled(p, "What it may sell", 20, -250, W - 40, 92)
    label(c, "GameFontHighlight", "Up to", 12, -35)
    local quality = { [0] = "|cff9d9d9dGrey|r", "|cffffffffWhite|r", "|cff1eff00Green|r", "|cff0070ddBlue|r", "|cffa335eePurple|r" }
    for q = 0, 4 do
      pill(c, quality[q], 62 + q * 98, -30, 94, function() return q <= track.sellMax() end, function() opt.sellMax = q end)
    end
    check(c, "Keep what the auction house pays more for", 8, -60, function() return opt.sellKeepAH ~= false end, function(v) opt.sellKeepAH = v end)
    local hint = panel(p, 20, -352, W - 40, 44)
    label(hint, "GameFontHighlightSmall", "Never sold: potions, food, arrows, and anything you did not loot in a tracked run. Click an item in the sell window to keep it.", 10, -8, W - 60, 0.84, 0.84, 0.84)
  end
  builders[6] = function(p)
    label(p, "GameFontNormalHuge", "|cff40d973You are set|r", 24, -26)
    label(p, "GameFontHighlight", "Walk into a dungeon and GoldSplit asks whether to time the run. That is all it needs from you.", 24, -60, W - 48)
    local c = titled(p, "What you chose", 24, -104, W - 48, 116)
    local vals = {}
    for i, name in ipairs({ "Windows", "Loot", "Rows", "Selling" }) do
      label(c, "GameFontHighlightSmall", name, 12, -30 - (i - 1) * 20, nil, 0.64, 0.64, 0.64)
      vals[i] = label(c, "GameFontHighlight", "", 120, -30 - (i - 1) * 20, W - 48 - 132)
    end
    repaint[#repaint + 1] = function()
      local v = view()
      vals[1]:SetText(v == "both" and "Gold window and split timer" or (v == "overview" and "Gold window" or "Split timer"))
      vals[2]:SetText(opt.lootFrom == "mail" and "By mail, counted when you collect it" or "From the mobs, counted as you pick it up")
      local n = 0
      for _, key in ipairs(K.rows) do if opt.rows[key] ~= false then n = n + 1 end end
      local under = 0
      for _, key in ipairs({ "prev", "bpt", "sob", "pb" }) do if track.info(key) then under = under + 1 end end
      if opt.srGold ~= false then under = under + 1 end
      vals[3]:SetText(n .. " in the gold window" .. (opt.speedrun and (", " .. under .. " under the timer") or ", a plain list of splits"))
      vals[4]:SetText(track.sellOn() and ("Asks at a vendor, up to " .. track.sellQuality(nil, true) .. " items") or "Off. /gsplit sell when you want it")
    end
    c = titled(p, "Good to know", 24, -232, W - 48, 96)
    local tips = { { "Move a window", "Drag it. Right-click the split timer for its menu." },
      { "All settings", "The gear button on the gold window, or /gsplit options." },
      { "This setup again", "Type /gsplit setup" } }
    for i, tp in ipairs(tips) do
      label(c, "GameFontHighlightSmall", tp[1], 12, -30 - (i - 1) * 20, nil, 0.64, 0.64, 0.64)
      label(c, "GameFontHighlight", tp[2], 120, -30 - (i - 1) * 20, W - 48 - 132)
    end
  end

  local function build()
    if ui.wizard then return ui.wizard end
    local w = CreateFrame("Frame", "GoldSplitWelcomeFrame", UIParent)
    ui.wizard = w
    w:SetSize(W, H + TITLE_H)
    w:SetFrameStrata("DIALOG")
    w:SetClampedToScreen(true)
    w:SetMovable(true)
    w:EnableMouse(true)
    local s = db.wizardWindow
    if s and s.point then
      w:SetPoint(s.point, UIParent, s.rel or s.point, s.x or 0, s.y or 0)
    else
      w:SetPoint("CENTER", UIParent, "CENTER", -160, 30)
    end
    fill(w, "BACKGROUND", 0.04, 0.04, 0.05, 0.96)
    local bar = CreateFrame("Frame", nil, w)
    bar:SetPoint("TOPLEFT", w, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", w, "TOPRIGHT", 0, 0)
    bar:SetHeight(TITLE_H)
    fill(bar, "BACKGROUND", 0, 0, 0, 1)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() w:StartMoving() end)
    bar:SetScript("OnDragStop", function()
      w:StopMovingOrSizing()
      local point, _, rel, x, y = w:GetPoint()
      db.wizardWindow = { point = point, rel = rel, x = x, y = y }
    end)
    local title = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    title:SetPoint("LEFT", bar, "LEFT", 12, 0)
    title:SetText("|cffffd100GoldSplit|r  |cff9a9a9asetup|r")
    accentLine(bar)
    local x = barButton(bar, "close")
    x:SetPoint("TOPRIGHT", w, "TOPRIGHT", -5, -5)
    x:SetScript("OnClick", close)   -- only puts it off: it opens again at the next login
    w.Close = x
    for i = 1, LAST do
      local p = CreateFrame("Frame", nil, w)
      p:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -TITLE_H)
      p:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", 0, 0)
      pages[i] = p
      local ok, err = pcall(builders[i], p)
      if not ok and db then db.lastError = { t = now(), where = "setup screen " .. i, err = tostring(err) } end
      p:Hide()
    end
    -- one footer for every screen but the first
    pages.foot.back = bigButton(w, "Back", 20, -(TITLE_H + H - 42), 90, 26, false, function() showPage(pages.at - 1) end)
    pages.foot.next = bigButton(w, "Next", W - 130, -(TITLE_H + H - 42), 110, 26, true, function()
      if pages.at >= LAST then
        flag("done", "Setup finished. /gsplit setup runs it again, and the gear button has every setting.")
      else
        showPage(pages.at + 1)
      end
    end)
    pages.foot.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pages.foot.note:SetPoint("BOTTOM", w, "BOTTOM", 0, 22)
    if pages.foot.note.SetTextColor then pages.foot.note:SetTextColor(0.64, 0.64, 0.64) end
    w:Hide()
    return w
  end

  showPage = function(n)
    build()
    local page = math.max(1, math.min(LAST, tonumber(n) or 1))
    pages.at = page
    for i, p in ipairs(pages) do if i == page then p:Show() else p:Hide() end end
    if page == 1 then
      pages.foot.back:Hide(); pages.foot.next:Hide(); pages.foot.note:SetText("")
    else
      pages.foot.back:Show(); pages.foot.next:Show()
      pages.foot.next.Label:SetText("|cff1a1a1a" .. (page == LAST and "Finish" or "Next") .. "|r")
      pages.foot.next.plain = page == LAST and "Finish" or "Next"
      pages.foot.note:SetText(page == LAST and "Finish marks setup as complete: it will not open by itself again" or ("Step " .. (page - 1) .. " of " .. #K.steps))
    end
    ui.wizard.page = page
    apply()
  end

  function track.openSetup(n)
    if not me then return end
    local w = build()
    w:Show()
    -- the split timer shows a run of yours (or a made-up one) while this is open, without
    -- switching anything on that you had off
    if ui.SetPreview and not ui.preview then
      pcall(ui.SetPreview, true, nil, true)
      ui.previewBySetup = true
    end
    showPage(n or 1)
  end
  function track.closeSetup() close() end
  -- At login: open it unless it was finished or dismissed. Never in a fight or a dungeon.
  function track.setupDue()
    if db.welcome ~= nil then return end
    local tries = 0
    local function try()
      if db.welcome ~= nil or track.setupOpen() then return end
      local busy = inInstance or (InCombatLockdown and InCombatLockdown())
      if not busy then track.openSetup(1) return end
      tries = tries + 1
      if tries < 30 and C_Timer and C_Timer.After then C_Timer.After(20, try) end
    end
    try()
  end
end

---------------------------------------------------------------------------
-- Selling dungeon loot. What was picked up in tracked runs is remembered per character
-- (me.unsold: item id -> count). At a vendor GoldSplit lists what it would sell and waits
-- for a click on Sell: nothing is ever sold without that click.
-- Offered: a stack no bigger than what the runs gave, with a vendor price, not above the
-- quality the player picked and (unless switched off) not worth more on the auction house.
-- Never offered: potions, food, arrows. Items the player clicked to keep stay listed, unsold.
---------------------------------------------------------------------------
do
  local QUALITY = { [0] = "Poor (grey)", "Common (white)", "Uncommon (green)", "Rare (blue)", "Epic (purple)" }
  local SHORT = { [0] = "grey", "white", "green", "blue", "purple" }
  local W, ROW, MAX_SHOWN, TOP, FOOT = 400, 20, 10, 80, 100
  local plan, selling

  function track.sellOn() return opt.sell ~= false end
  function track.sellMax()
    local q = math.floor(tonumber(opt.sellMax) or 3)
    return math.max(0, math.min(4, q))
  end
  function track.sellQuality(q, short) return (short and SHORT or QUALITY)[q or track.sellMax()] end
  function track.sellKept()
    local n = 0
    for _ in pairs(db.sellKeep or {}) do n = n + 1 end
    return n
  end

  function track.gotLoot(id, count)
    me.unsold = me.unsold or {}
    me.unsold[id] = (me.unsold[id] or 0) + count
  end
  -- The first login with this version: start from the runs of the last twelve hours, so
  -- what is in the bags from today's farming can be sold straight away.
  function track.seedUnsold()
    me.unsold = {}
    local cut = now() - 12 * 3600
    for _, r in ipairs(me.runs or {}) do
      if type(r) == "table" and (r.t0 or 0) >= cut then
        for id, n in pairs(r.loot or {}) do track.gotLoot(id, n) end
      end
    end
  end

  -- May this item be sold? Returns its vendor price, its link and its quality, or nil.
  local function verdict(id)
    local name, link, quality, _, sell, bind = itemInfo(id)
    if not name then return nil end
    sell, quality = sell or 0, quality or 1
    if sell <= 0 or quality > track.sellMax() then return nil end
    local _, _, _, _, _, classID = safe((C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant, id)
    if classID == 0 or classID == 6 then return nil end   -- potions, food, arrows: you use those
    if opt.sellKeepAH ~= false then
      if (valueOf(id) or 0) > sell then return nil end
      -- with no price addon nothing is known about the auction house: keep what could be worth posting
      if not priceSource() and quality >= 2 and bind ~= 1 then return nil end
    end
    return sell, link or name, quality
  end

  -- Walk the bags. Returns the list of what can be sold, or nil when the bags cannot be read.
  -- It also forgets loot that has left the bags some other way.
  local function scan()
    local C = C_Container
    if not (me and C and C.GetContainerNumSlots and C.GetContainerItemInfo and C.UseContainerItem) then return nil end
    me.unsold = me.unsold or {}
    local bagHas, list, stacks, slotsSeen = {}, {}, {}, 0
    for bag = 0, 5 do
      local n = tonumber((safe(C.GetContainerNumSlots, bag))) or 0
      slotsSeen = slotsSeen + n
      for slot = 1, n do
        local info = safe(C.GetContainerItemInfo, bag, slot)
        local id = type(info) == "table" and info.itemID or nil
        if id and not (issecretvalue and issecretvalue(id)) then
          local count = tonumber(info.stackCount) or 1
          bagHas[id] = (bagHas[id] or 0) + count
          if me.unsold[id] and not info.isLocked and not info.hasNoValue then
            stacks[id] = stacks[id] or {}
            stacks[id][#stacks[id] + 1] = { bag, slot, count }
          end
        end
      end
    end
    if slotsSeen == 0 then return nil end
    -- per item: whole stacks only, the biggest first, up to what the runs gave
    for id, st in pairs(stacks) do
      local sell, link, quality = verdict(id)
      if sell then
        table.sort(st, function(a, b) return a[3] > b[3] end)
        local left, e = me.unsold[id], nil
        for _, s in ipairs(st) do
          if s[3] <= left then
            left = left - s[3]
            if not e then
              e = { id = id, link = link, quality = quality, sell = sell, count = 0, slots = {} }
              list[#list + 1] = e
            end
            e.count = e.count + s[3]
            e.slots[#e.slots + 1] = s
          end
        end
      end
    end
    for id, n in pairs(me.unsold) do
      local have = bagHas[id] or 0
      if have <= 0 then me.unsold[id] = nil elseif n > have then me.unsold[id] = have end
    end
    table.sort(list, function(a, b)
      if a.quality ~= b.quality then return a.quality > b.quality end
      if a.sell * a.count ~= b.sell * b.count then return a.sell * a.count > b.sell * b.count end
      return a.id < b.id
    end)
    return list
  end

  local function totals()
    local n, sum = 0, 0
    for _, e in ipairs(plan or {}) do
      if not e.keep then n, sum = n + e.count, sum + e.sell * e.count end
    end
    return n, sum
  end

  local refresh
  local function button(parent, text, x, w, primary, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 14)
    b:SetSize(w, 28)
    fill(b, "BACKGROUND", primary and ACCENT[1] or 0.11, primary and ACCENT[2] or 0.11, primary and ACCENT[3] or 0.13, 1)
    fill(b, "HIGHLIGHT", 1, 1, 1, primary and 0.18 or 0.07)
    local fs = b:CreateFontString(nil, "OVERLAY", primary and "GameFontNormalLarge" or "GameFontHighlight")
    fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    fs:SetText(primary and ("|cff1a1a1a" .. text .. "|r") or text)
    b.Label, b.plain = fs, text
    b:SetScript("OnClick", function() onClick() end)
    return b
  end

  local function sellAll()
    if selling or not plan or not state.merchant then return end
    if InCombatLockdown and InCombatLockdown() then say("Not while you are in a fight.") return end
    local C = C_Container
    local queue = {}
    for _, e in ipairs(plan) do
      if not e.keep then
        for _, s in ipairs(e.slots) do queue[#queue + 1] = { bag = s[1], slot = s[2], count = s[3], id = e.id, sell = e.sell } end
      end
    end
    if #queue == 0 then return end
    selling = true
    if ui.sell then ui.sell:Hide() end
    -- when it is over: count what really left the bags, and say so
    local function report()
      local sold, value, kept = 0, 0, 0
      for _, q in ipairs(queue) do
        if q.used and not q.sold then
          local info = safe(C.GetContainerItemInfo, q.bag, q.slot)
          q.sold = not (type(info) == "table" and info.itemID == q.id and (tonumber(info.stackCount) or 1) == q.count)
        end
        if q.sold then
          sold, value = sold + q.count, value + q.sell * q.count
          local n = (me.unsold[q.id] or 0) - q.count
          me.unsold[q.id] = n > 0 and n or nil
        else
          kept = kept + q.count
        end
      end
      selling, plan = nil, nil
      if sold > 0 then
        say(string.format("Sold %d %s for %s.", sold, sold == 1 and "item" or "items", coins(value)))
      end
      if kept > 0 then
        say(string.format("%d %s not sold%s.", kept, kept == 1 and "item was" or "items were",
          state.merchant and "" or ": the vendor window closed"))
      end
    end
    -- One at a time, and the next only when the last has left the bags. Selling several in
    -- one go makes the game answer "That object is busy" (seen on Forever) and drop the rest.
    local at, sentAt = 1, 0
    local clock = GetTime or now
    local function step()
      local q = queue[at]
      if not q or not state.merchant then C_Timer.After(0.5, report) return end
      local info = safe(C.GetContainerItemInfo, q.bag, q.slot)
      local there = type(info) == "table" and info.itemID == q.id and (tonumber(info.stackCount) or 1) == q.count
      if not there then
        -- gone: sold if we asked for it, otherwise moved by the player and left alone
        q.sold = q.used or nil
        at = at + 1
        step()
        return
      end
      if not info.isLocked and (not q.used or (clock() - sentAt) >= 1) then
        if (q.tries or 0) >= 3 then
          at = at + 1          -- the game will not take it: leave it and go on
          step()
          return
        end
        q.tries = (q.tries or 0) + 1
        if pcall(C.UseContainerItem, q.bag, q.slot) then q.used, sentAt = true, clock() end
      end
      C_Timer.After(0.1, step)
    end
    step()
  end

  local function build()
    if ui.sell then return ui.sell end
    local f = CreateFrame("Frame", "GoldSplitSellFrame", UIParent)
    ui.sell = f
    f:SetSize(W, TITLE_H + TOP + FOOT)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    local s = db.sellWindow
    if s and s.point then
      f:SetPoint(s.point, UIParent, s.rel or s.point, s.x or 0, s.y or 0)
    else
      f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
    fill(f, "BACKGROUND", 0.04, 0.04, 0.05, 0.96)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    bar:SetHeight(TITLE_H)
    fill(bar, "BACKGROUND", 0, 0, 0, 1)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
      f:StopMovingOrSizing()
      local point, _, rel, x, y = f:GetPoint()
      db.sellWindow = { point = point, rel = rel, x = x, y = y }
    end)
    local title = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    title:SetPoint("LEFT", bar, "LEFT", 12, 0)
    title:SetText("|cffffd100GoldSplit|r  |cff9a9a9asell loot|r")
    accentLine(bar)
    local x = barButton(bar, "close")
    x:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -5)
    x:SetScript("OnClick", function() f:Hide() end)
    f.Close = x

    local function text(font, r, g, b)
      local fs = f:CreateFontString(nil, "OVERLAY", font)
      fs:SetJustifyH("LEFT")
      if fs.SetWidth then fs:SetWidth(W - 28) end
      if fs.SetWordWrap then fs:SetWordWrap(true) end
      if r and fs.SetTextColor then fs:SetTextColor(r, g, b) end
      return fs
    end
    f.Head = text("GameFontNormalLarge")
    f.Head:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(TITLE_H + 12))
    f.Sub = text("GameFontHighlightSmall", 0.64, 0.64, 0.64)
    f.Sub:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(TITLE_H + 36))
    f.rows = {}
    for i = 1, MAX_SHOWN do
      local row = CreateFrame("Button", nil, f)
      row:SetSize(W - 28, ROW)
      row:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -(TITLE_H + TOP) - (i - 1) * ROW)
      local hl = fill(row, "HIGHLIGHT", 1, 0.82, 0, 0.12)
      if hl.SetBlendMode then hl:SetBlendMode("ADD") end
      local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      name:SetPoint("LEFT", row, "LEFT", 4, 0)
      if name.SetWidth then name:SetWidth(W - 28 - 118) end
      name:SetJustifyH("LEFT")
      if name.SetWordWrap then name:SetWordWrap(false) end
      local price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      price:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      price:SetJustifyH("RIGHT")
      row.Name, row.Price = name, price
      row:SetScript("OnClick", function(self)
        local e = self.entry
        if not e or selling then return end
        e.keep = (not e.keep) or nil
        db.sellKeep = db.sellKeep or {}
        db.sellKeep[e.id] = e.keep
        refresh()
        if ui.SyncOptions then ui.SyncOptions() end
      end)
      f.rows[i] = row
    end
    f.More = text("GameFontHighlightSmall", 0.64, 0.64, 0.64)
    f.More:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 86)
    f.Note = text("GameFontHighlightSmall", 0.64, 0.64, 0.64)
    f.Note:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 50)
    f.Note:SetText("Click an item to keep it, now and next time. Click it again to sell it. More under Selling in /gsplit options.")
    local half = (W - 38) / 2
    f.Sell = button(f, "Sell", 14, half, true, sellAll)
    f.Later = button(f, "Not now", 14 + half + 10, half, false, function() f:Hide() end)
    f:Hide()
    return f
  end

  refresh = function()
    local f = ui.sell
    if not f or not plan then return end
    local n, sum = totals()
    if n > 0 then
      f.Head:SetText(string.format("Sell %d %s for %s?", n, n == 1 and "item" or "items", coins(sum)))
    else
      f.Head:SetText("Nothing to sell")
    end
    f.Sub:SetText("Loot from your dungeon runs, up to " .. track.sellQuality(nil, true) .. " quality."
      .. (opt.sellKeepAH ~= false and " What the auction house pays more for stays in your bags." or ""))
    local shown = math.min(#plan, MAX_SHOWN)
    for i, row in ipairs(f.rows) do
      local e = plan[i]
      row.entry = e
      if e and i <= shown then
        local many = e.count > 1 and (" x" .. e.count) or ""
        if e.keep then
          local plain = tostring(e.link):match("%[(.-)%]") or tostring(e.link)
          row.Name:SetText("|cff808080" .. plain .. many .. "|r")
          row.Price:SetText("|cff808080kept|r")
        else
          row.Name:SetText(tostring(e.link) .. many)
          row.Price:SetText(coins(e.sell * e.count))
        end
        row.plain = "sell row " .. i
        row:Show()
      else
        row:Hide()
      end
    end
    local more, moreValue = 0, 0
    for i = shown + 1, #plan do
      if not plan[i].keep then more, moreValue = more + plan[i].count, moreValue + plan[i].sell * plan[i].count end
    end
    f.More:SetText(more > 0 and string.format("and %d more, worth %s", more, coins(moreValue)) or "")
    f:SetSize(W, TITLE_H + TOP + shown * ROW + FOOT + (more > 0 and 16 or 0))
    f.Sell.Label:SetText(n > 0 and "|cff1a1a1aSell|r" or "|cff5a5a5aSell|r")
  end

  -- The vendor window opened (asked = nil), or /gsplit sell was typed (asked = true).
  function track.sellOffer(asked)
    if selling or not me then return end
    if not state.merchant then
      if asked then say("Open a vendor first, then type /gsplit sell.") end
      return
    end
    local list = scan()
    if not list then
      if asked then say("Your bags cannot be read right now.") end
      return
    end
    if not asked and not track.sellOn() then return end
    local open = 0
    for _, e in ipairs(list) do
      e.keep = (db.sellKeep and db.sellKeep[e.id]) or nil
      if not e.keep then open = open + 1 end
    end
    if open == 0 and not (asked and #list > 0) then
      if asked then say("Nothing from your dungeon runs to sell here.") end
      return
    end
    plan = list
    build()
    refresh()
    ui.sell:Show()
  end
  function track.sellClose()
    if ui.sell then ui.sell:Hide() end
    if not selling then plan = nil end
  end
end

-- /gsplit mailprobe, at an open mailbox: notes what the game reports about its "Lost Item"
-- mails (sender, subject, attachments, text) in the saved file, so their handling can be built
-- on what is really there. Other mail is counted and not looked at. Nothing is taken.
function track.mailProbe()
  if not (GetInboxNumItems and GetInboxHeaderInfo) then say("This client has no mailbox functions GoldSplit can read.") return end
  local n = tonumber((safe(GetInboxNumItems))) or 0
  local out = { at = now(), inbox = n, other = 0, mails = {} }
  local function plainText(v)
    if issecretvalue and issecretvalue(v) then return "<hidden by the game>" end
    if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then return v end
    return nil
  end
  for i = 1, math.min(n, 50) do
    local _, _, sender, subject, money, cod, daysLeft, itemCount, wasRead, wasReturned = safe(GetInboxHeaderInfo, i)
    local sn, sj = plainText(sender), plainText(subject)
    local lost = (type(sn) == "string" and sn:find("Lost and Found", 1, true)) or (type(sj) == "string" and sj:find("Lost Item", 1, true))
    if not lost then
      out.other = out.other + 1
    else
      local m = { i = i, sender = sn, subject = sj, money = plainText(money), cod = plainText(cod), days = plainText(daysLeft),
        itemCount = plainText(itemCount), wasRead = plainText(wasRead), returned = plainText(wasReturned), items = {} }
      for j = 1, 16 do
        local name, itemID, _, count, quality = safe(GetInboxItem, i, j)
        if name or itemID then
          m.items[#m.items + 1] = { name = plainText(name), id = plainText(itemID), count = plainText(count), quality = plainText(quality),
            link = plainText((safe(GetInboxItemLink, i, j))) }
        end
      end
      if GetInboxText then m.text = plainText((safe(GetInboxText, i))) end
      out.mails[#out.mails + 1] = m
    end
  end
  db.mailProbe = out
  say(string.format("Mail probe: %d mails in the inbox, %d of them Lost Item mails noted. /reload to save it.", n, #out.mails))
end

SlashCmdList["GOLDSPLIT"] = function(input)
  input = input or ""
  local cmd, rest = input:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if not me then say("Not loaded yet.") return end
  if cmd == "mailprobe" then
    track.mailProbe()
  elseif cmd == "note" and rest ~= "" then
    me.notes[#me.notes + 1] = { now(), rest }
    logEvent("note", rest)
    say("Noted.")
  elseif cmd == "track" or cmd == "untrack" then
    -- an item link (shift-click) or an item ID
    local id = tonumber(rest:match("item:(%d+)")) or tonumber(rest:match("^(%d+)"))
    if not id then
      local names = {}
      for _, name in pairs(db.tracked) do names[#names + 1] = tostring(name) end
      say("Cooldown reminders: " .. (#names > 0 and table.concat(names, ", ") or "none") .. ". Add one with /gsplit track and a shift-clicked item, remove it with /gsplit untrack.")
    elseif cmd == "untrack" then
      local name = db.tracked[id]
      db.tracked[id] = nil
      for _, c in pairs(db.chars) do if c.cooldowns then c.cooldowns[id] = nil end end
      say(name and ("No longer reminding you about " .. tostring(name) .. ".") or "That item was not tracked.")
    else
      db.tracked[id] = itemInfo(id) or ("item " .. id)
      say("I will remind you when " .. db.tracked[id] .. " is off cooldown.")
    end
  elseif cmd == "farms" or cmd == "farm" then
    creditWorld()
    ui.report.farms()
  elseif cmd == "drops" or cmd == "drop" then
    creditWorld()
    ui.report.drops(rest)
  elseif cmd == "raid" then
    ui.report.raid(rest)
  elseif cmd == "goal" then
    ui.report.goal(rest)
  elseif cmd == "splits" or cmd == "split" then
    local arg = (rest or ""):lower()
    if arg == "" or arg == "on" or arg == "off" or arg == "show" or arg == "hide" then
      if arg == "" then opt.splitsShown = (opt.splitsShown == false) else opt.splitsShown = (arg == "on" or arg == "show") end
      if opt.splitsShown then opt.hideAll = nil end
      say("Splits window " .. (opt.splitsShown and "on. It appears inside a tracked dungeon run." or "off."))
      if ui.RefreshSplits then ui.RefreshSplits() end
      if ui.SyncOptions then ui.SyncOptions() end
    else
      ui.PrintRoutes(arg == "list" and "" or rest)
    end
  elseif cmd == "sell" then
    track.sellOffer(true)
  elseif cmd == "routes" or cmd == "route" then
    ui.PrintRoutes(rest)
  elseif cmd == "speedrun" then
    local arg = (rest or ""):lower()
    if arg == "on" then opt.speedrun = true elseif arg == "off" then opt.speedrun = false else opt.speedrun = not opt.speedrun end
    if opt.speedrun then opt.splitsShown = true; opt.hideAll = nil end
    say("Speedrun mode " .. (opt.speedrun and "on. The splits window now shows the big timer." or "off."))
    if ui.RefreshSplits then ui.RefreshSplits() end
    if ui.SyncOptions then ui.SyncOptions() end
  elseif cmd == "preview" then
    ui.SetPreview(not ui.preview)
    say(ui.preview and "Preview on: the splits window shows one of your runs so you can place it. /gsplit preview again to stop." or "Preview off.")
    if ui.SyncOptions then ui.SyncOptions() end
  elseif cmd == "compare" then
    opt.compare = (opt.compare == "best") and "pb" or "best"
    say("Splits now compare against " .. (opt.compare == "best" and "your best segments." or "your personal best run."))
    if ui.RefreshSplits then ui.RefreshSplits() end
    if ui.SyncOptions then ui.SyncOptions() end
  elseif cmd == "reset" then
    ui.ResetInstances()
  elseif cmd == "toggle" or cmd == "all" then
    ui.ToggleAll()
  elseif cmd == "minimap" then
    opt.minimapButton = (opt.minimapButton == false)
    ui.ApplyMinimapButton()
    say(opt.minimapButton and "Minimap button on." or "Minimap button off.")
    if ui.SyncOptions then ui.SyncOptions() end
  elseif cmd == "show" then
    showWindow(true)
  elseif cmd == "hide" then
    showWindow(false)
  elseif cmd == "setup" or cmd == "welcome" then
    track.openSetup(1)
  elseif cmd == "options" or cmd == "config" or cmd == "opt" or cmd == "settings" then
    openOptions((rest or ""):lower():find("bliz") and "blizzard" or "show")
  elseif cmd == "lock" then
    if (rest or ""):lower():find("split") then
      opt.splitsLocked = not opt.splitsLocked
      say(opt.splitsLocked and "Splits window locked." or "Splits window unlocked.")
    else
      opt.locked = not opt.locked
      if ui.frame then ui.Apply() end
      say(opt.locked and "Main window locked." or "Main window unlocked.")
    end
    if ui.SyncOptions then ui.SyncOptions() end
  elseif cmd == "ask" then
    db.autoTrack = {}
    say("I will ask before tracking every dungeon again.")
  elseif cmd == "side" then
    buildWindow()
    cycleSide()
    ui.Apply()
  elseif cmd == "boss" then
    local guid = UnitGUID("target")
    local kind, _, _, _, _, npcID = strsplit("-", guid or "")
    npcID = tonumber(npcID)
    if kind == "Creature" and npcID then
      db.bosses[npcID] = UnitName("target")
      say(UnitName("target") .. " is now counted as a boss.")
    else
      say("Target the boss first, then type /gsplit boss.")
    end
  elseif cmd == "best" then
    local any
    for inst, rec in pairs(me.records) do
      for nb, b in pairs(rec.best) do
        any = true
        say(string.format("%s, %d bosses: best %s on %s (%s). %d runs, average %s.", inst, nb, clock(b.t), tostring(b.day), money(b.value),
          rec.runs, rec.runs > 0 and clock(rec.time / rec.runs) or "-"))
      end
    end
    if not any then say("No records yet.") end
  elseif cmd == "runs" then
    local shown = 0
    for i = #me.runs, 1, -1 do
      if not me.runs[i].skip then
        printRun(me.runs[i], true)
        shown = shown + 1
      end
      if shown >= 8 then break end
    end
    if shown == 0 then say("No runs recorded yet.") end
  elseif cmd == "snap" then
    snapGear(); snapStats(); snapProfessions(); snapBags(); readCooldowns(); snapMoney("manual")
    say("Snapshot taken. /reload to write it to disk.")
  else
    say("v" .. VERSION .. ". Gold " .. money(GetMoney()) .. ". " .. #me.runs .. " runs recorded. Item prices: " .. (priceSource() or "vendor price only") .. ".")
    local r = currentRun()
    if r then say("In " .. (r.inst or "?") .. " for " .. clock(now() - r.t0) .. ", coin " .. money(r.coin) .. ", loot " .. money(r.value) .. ".") end
    checkReminders(true)
    if db.lastError then say("Last error (" .. tostring(db.lastError.where) .. "): " .. tostring(db.lastError.err)) end
    say("|cffffd100/gsplit options|r opens the settings, where every setting and command is listed. |cffffd100/gsplit setup|r runs the first-time setup.")
    say("Windows: toggle (all of them), show, hide, lock, lock splits, splits, speedrun, compare, preview, side. Reports: farms, drops <farm>, routes, runs, best, raid, goal <gold> <name>.")
    say("Other: ask, boss, track <item>, untrack <item>, note <text>, snap. Data is saved on /reload or logout.")
  end
end

-- The addon menu button near the minimap (named in the .toc).
-- Left click: every window off or on. Right click: setup.
function GoldSplit_OnAddonCompartmentClick(_, button)
  if not me then return end
  if button == "RightButton" then
    openOptions("show")
  else
    ui.ToggleAll()
  end
end

function GoldSplit_OnAddonCompartmentEnter(_, button)
  if not GameTooltip or not me then return end
  pcall(function()
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    GameTooltip:SetText("GoldSplit", 1, 0.82, 0)
    GameTooltip:AddLine("Left click: " .. (opt.hideAll and "show" or "hide") .. " all windows", 1, 1, 1)
    GameTooltip:AddLine("Right click: settings", 1, 1, 1)
    GameTooltip:Show()
  end)
end

function GoldSplit_OnAddonCompartmentLeave()
  if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end
end

---------------------------------------------------------------------------
-- A plain button on the minimap. It does what the addon menu entry does, and
-- it is what minimap addons that gather buttons into one panel look for.
-- Drag it around the minimap edge. Setup or /gsplit minimap turns it off.
---------------------------------------------------------------------------
-- It is made as soon as GoldSplit's saved settings are loaded, before login: minimap
-- addons gather the buttons once at login, and one made later is left on the map.
function ui.ApplyMinimapButton()
  if not Minimap or not CreateFrame then return end
  GoldSplitDB = GoldSplitDB or {}
  local saved = GoldSplitDB
  local b = ui.mini
  if saved.opt and saved.opt.minimapButton == false then
    if b then b:Hide() end
    return
  end
  if b then b:Show() return end
  b = CreateFrame("Button", "GoldSplitMinimapButton", Minimap)
  ui.mini = b
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  b.icon = icon   -- the field name minimap addons look for
  icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", 0, 0)
  local ring = b:CreateTexture(nil, "OVERLAY")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ring:SetSize(53, 53)
  ring:SetPoint("TOPLEFT", 0, 0)
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local function place()
    local a = math.rad(tonumber(saved.minimapAngle) or 215)
    local r = ((Minimap.GetWidth and Minimap:GetWidth()) or 140) / 2 + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
  end
  local function follow()
    local ok = pcall(function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      saved.minimapAngle = math.deg(math.atan2(cy / sc - my, cx / sc - mx))
    end)
    if ok then place() end
  end
  b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", follow) end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", function(_, button) GoldSplit_OnAddonCompartmentClick(nil, button) end)
  b:SetScript("OnEnter", function(self) GoldSplit_OnAddonCompartmentEnter(nil, self) end)
  b:SetScript("OnLeave", GoldSplit_OnAddonCompartmentLeave)
  place()
end

do
  local boot = CreateFrame("Frame")
  boot:RegisterEvent("ADDON_LOADED")
  boot:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    pcall(ui.ApplyMinimapButton)
  end)
end
