-- minimal WoW API mock
T = 1797040000; GT = 5000
function time() return T end
function GetServerTime() return T end
function GetTime() return GT end
function date(f) return "2026-12-12" end
unpack = unpack or table.unpack
strsplit = function(sep, s) local out = {} for p in (s..sep):gmatch("(.-)"..sep:gsub("%-","%%-")) do out[#out+1]=p end return unpack(out) end
local timers = {}
C_Timer = { After=function(d,f) timers[#timers+1]={T+d,f} end, NewTicker=function(d,f) timers[#timers+1]={T+d,f,d} end }
function tick(frac) GT=GT+frac; for _,fr in ipairs(FRAMES) do if fr.scripts.OnUpdate and fr.shown then fr.scripts.OnUpdate(fr, frac) end end end
function advance(sec) T=T+sec; GT=GT+sec
  local i=1
  while i<=#timers do local t=timers[i]
    if t[1]<=T then if t[3] then t[1]=T+t[3]; i=i+1 else table.remove(timers,i) end; t[2]() else i=i+1 end
  end
  for _,fr in ipairs(FRAMES) do if fr.scripts.OnUpdate and fr.shown then fr.scripts.OnUpdate(fr, 1.1) end end
end
DEFAULT_CHAT_FRAME = { AddMessage=function(_,m) print("CHAT:", (m:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))) end }
FRAMES = {}
GameFontHighlight = { GetFont=function() return "Fonts\\FRIZQT__.TTF", 12, "" end }
local function plainText(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
local function newFS() return { SetAlpha=function(s,a) s.alpha=a end, SetWidth=function(s,w) s.w=w end, GetStringWidth=function(s) return #plainText(s.text) * 6.5 end, SetFont=function(s,f,sz) s.size=sz end, SetHeight=function(s,h) s.h=h end, ClearAllPoints=function() end, Show=function() end, Hide=function() end, SetTextColor=function() end, SetPoint=function() end, SetJustifyH=function() end, SetWordWrap=function() end, SetText=function(s,t) s.text=t end } end
function CreateFrame(kind, name, parent, template)
  local fr = { scripts={}, events={}, shown=true }
  fr.kind=kind; fr.frameName=name; fr.parent=parent
  fr.SetScript=function(s,k,f) s.scripts[k]=f end
  fr.RegisterUnitEvent=function(s,e,u) s.events[e]=true; s.unitEvents=s.unitEvents or {}; s.unitEvents[e]=u end
  fr.SetParent=function(s,p) s.parent=p end
  fr.GetLeft=function(s) if NOLEFT then return nil end return 100 end; fr.GetTop=function(s) if NOLEFT then return nil end return 700 end
  fr.SetScale=function(s,v) s.scale=v end; fr.GetScale=function(s) return s.scale or 1 end
  fr.IsMouseOver=function(s) return MOUSEOVER == s end
  fr.SetSize=function(s,w,h) s.width=w; s.height=h end
  fr.SetPoint=function(s,...) s.point={...} end
  fr.GetText=function(s) return s.text end
  fr.HasFocus=function() return false end
  for _,m in ipairs{"SetFrameLevel","SetAutoFocus","SetNumeric","SetMaxLetters","ClearFocus","SetAlpha"} do fr[m]=function() end end
  fr.RegisterEvent=function(s,e) s.events[e]=true end
  fr.UnregisterEvent=function(s,e) s.events[e]=nil end
  for _,m in ipairs{"SetFrameStrata","SetClampedToScreen","SetMovable","EnableMouse","RegisterForDrag","SetBackdrop","SetBackdropColor","SetBackdropBorderColor","StartMoving","StopMovingOrSizing","ClearAllPoints"} do fr[m]=function() end end
  fr.SetText=function(s,t) s.text=t end
  fr.GetPoint=function() return "CENTER",nil,"CENTER",0,0 end
  fr.Show=function(s) s.shown=true end; fr.Hide=function(s) s.shown=false end; fr.IsShown=function(s) return s.shown end
  fr.CreateTexture=function() local t={} for _,m in ipairs{"SetTexture","SetTexCoord","SetAllPoints","SetColorTexture","SetBlendMode","SetVertexColor","SetPoint","SetHeight","ClearAllPoints","SetSize"} do t[m]=function() end end t.shown=true t.Show=function(s) s.shown=true end t.Hide=function(s) s.shown=false end return t end
  for _,m in ipairs{"SetHeight","SetWidth"} do fr[m]=function() end end
  for _,m in ipairs{"SetNormalTexture","SetHighlightTexture","SetCheckedTexture","SetThumbTexture"} do fr[m]=function(_, path) if type(path)=="string" and path:lower():find("addons") then error("addon texture file referenced: "..path) end end end
  fr.GetHighlightTexture=function() return {SetVertexColor=function() end} end
  fr.GetChecked=function(s) return s.checked end
  fr.SetChecked=function(s,v) s.checked=v end
  for _,m in ipairs{"SetResizeBounds","SetResizable","RegisterForClicks","StartSizing","SetOrientation","SetThumbTexture","SetMinMaxValues","SetValueStep","SetObeyStepOnDrag"} do fr[m]=function() end end
  fr.GetWidth=function() return 250 end
  fr.SetValue=function(s,v) s.value=v; if s.scripts.OnValueChanged then s.scripts.OnValueChanged(s,v) end end
  fr.GetHeight=function() return 200 end
  fr.CreateFontString=function() local fs=newFS(); fr.fs=fr.fs or {}; fr.fs[#fr.fs+1]=fs; return fs end
  FRAMES[#FRAMES+1]=fr; return fr
end
UIParent = { GetEffectiveScale=function() return 0.8 end }; BackdropTemplateMixin = {}
Minimap = { GetWidth=function() return 140 end, GetCenter=function() return 700, 500 end, GetEffectiveScale=function() return 0.8 end }
function GetCursorPosition() return 800, 400 end
TIPS = {}
GameTooltip = { SetOwner=function() end, SetText=function(_,t) TIPS[#TIPS+1]=t end, AddLine=function() end, Show=function() end, Hide=function() end }
function fire(ev, ...) for _,fr in ipairs(FRAMES) do if fr.events[ev] and fr.scripts.OnEvent then fr.scripts.OnEvent(fr, ev, ...) end end end
MONEY=700000; function GetMoney() return MONEY end
PNAME, PSUR, PCLASS = "Bubbi", "Hunter", "HUNTER"
function UnitName(u) if u=="target" then return "Princess Theradras" end return PNAME, PSUR end
function GetRealmName() return "" end
C_GameRules={IsGameRuleActive=function(r) return r=="pvp" end}; Enum={GameRule={RPRuleset="rp",PvPRuleset="pvp",HardcoreRuleset="hc"}}
function UnitClass() return PCLASS, PCLASS end
function UnitFactionGroup() return "Alliance" end
function UnitLevel() return 60 end; function UnitHealthMax() return 4442 end; function UnitPowerMax() return 3705 end
function UnitStat(u,i) return 100,200+i end
function UnitRangedAttackPower() return 900,50,0 end; function UnitAttackPower() return 800,0,0 end
function GetRangedCritChance() return 27.5 end; function GetCritChance() return 20 end; function GetHitModifier() return 5.6 end
function UnitArmor() return 2000,2448 end
function UnitIsDeadOrGhost() return DEAD end
function UnitGUID() return "Creature-0-1-2-3-12201-000" end
function GetInventoryItemLink(u,s) if s==16 then return "|cff0070dd|Hitem:279910::::|h[Beastslayer's Trident]|h|r" end end
function GetInventoryItemID() return 279910 end
ITEMS = { [8170]={"Rugged Leather",1,50,500,0}, [11111]={"Boss Blue",3,55,35000,1}, [7067]={"Elemental Earth",1,50,400,0}, [15409]={"Refined Deeprock Salt",1,50,100,0}, [279910]={"Beastslayer's Trident",3,62,68000,1} }
C_Item = { GetItemInfo=function(id) if type(id)=="string" then id=tonumber(id:match("item:(%d+)")) end local i=ITEMS[id]; if not i then return nil end
  return i[1],"|cffffffff|Hitem:"..id.."|h["..i[1].."]|h|r",i[2],i[3],nil,nil,nil,nil,nil,nil,i[4],nil,nil,i[5] end,
  GetItemCount=function(id) return id==15846 and 1 or 0 end }
TSMCALLS = 0
TSM_API = { GetCustomPriceValue=function(src,is) TSMCALLS = TSMCALLS + 1; local id=tonumber(is:match("%d+")); return ({[8170]=1400,[7067]=7500,[11111]=99999})[id] end }
function GetProfessions() return 1,2 end
function GetProfessionInfo(i) if i==1 then return "Leatherworking",nil,250,300,nil,nil,165 else return "Skinning",nil,300,300,nil,nil,393 end end
C_Container = { GetContainerNumSlots=function(b) return b>=0 and b<=4 and 16 or 0 end, GetContainerItemInfo=function(b,s) if s==1 then return {itemID=8170, stackCount=20} end end,
  GetItemCooldown=function(id) return CDSTART or 0, CDDUR or 0, 1 end }
C_TradeSkillUI = { GetChildProfessionInfo=function() return {parentProfessionName="Leatherworking", skillLevel=250, maxSkillLevel=300} end,
  GetAllRecipeIDs=function() return {1,2} end,
  GetRecipeInfo=function(id) return {name="Recipe"..id, learned=(id==1), relativeDifficulty=0} end,
  GetRecipeSchematic=function(id) return {outputItemID=8206, quantityMin=1, reagentSlotSchematics={{reagents={{itemID=4304}}, quantityRequired=14}}} end,
  GetRecipeCooldown=function() return 0 end }
function GetNumTrainerServices() return 1 end
function GetTrainerServiceInfo() return "Nightscape Boots","","available" end
function GetTrainerServiceCost() return 5000 end
function GetTrainerServiceSkillReq() return "Leatherworking",235 end
INSIDE=false
function IsInInstance() return INSIDE, INSIDE and "party" or "none" end
function GetInstanceInfo() return "Maraudon","party",1,nil,nil,nil,nil,349 end
function GetRealZoneText() return "Maraudon" end
function CombatLogGetCurrentEventInfo() return unpack(CLEU) end
LOOT_ITEM_SELF="You receive loot: %s."; LOOT_ITEM_PUSHED_SELF="You receive item: %s."; LOOT_ITEM_CREATED_SELF="You create: %s."
INSTANCE_RESET_SUCCESS="%s has been reset."
TRANSFER_ABORT_TOO_MANY_INSTANCES="You have entered too many instances recently."
INSTANCE_RESET_FAILED="Cannot reset %s.  There are players still inside the instance."
SlashCmdList = {}
ChatTypeInfo = {RAID_WARNING={}}; RaidWarningFrame={}; RAIDNOTICE = {}; function RaidNotice_AddMessage(_, m) RAIDNOTICE[#RAIDNOTICE+1]=m end; SOUNDS = {}; function PlaySound(id) SOUNDS[#SOUNDS+1]=id end

POPUPS = {}
StaticPopupDialogs = {}
function StaticPopup_Show(which, arg) local p={which=which,arg=arg}; POPUPS[#POPUPS+1]=p; return p end
function StaticPopup_Hide() end

C_Item.GetItemIconByID=function(id) return 134400 end

Settings = { RegisterCanvasLayoutSubcategory=function(c,p,n) SUBPAGE=n return {} end, RegisterCanvasLayoutCategory=function(p,n) return {GetID=function() return 42 end} end, RegisterAddOnCategory=function() REGISTERED=true end, OpenToCategory=function(id) OPENED=id end }
