dofile("mock.lua")
CHAT = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT + 1] = (m:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^GoldSplit: ", "")) end }
PASS, FAIL = 0, 0
function check(cond, label, detail)
  if cond then PASS = PASS + 1 else FAIL = FAIL + 1; print("FAIL  " .. label .. (detail and ("  -> " .. tostring(detail)) or "")) end
end
function strip(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " ")) end
function load_addon()
  local chunk = assert(loadfile("../GoldSplit.lua"))
  chunk("GoldSplit"); fire("PLAYER_LOGIN"); advance(5); advance(5)
end
function relog(name, sur, class)
  fire("PLAYER_LOGOUT")
  FRAMES = {}
  PNAME, PSUR, PCLASS = name, sur, class
  load_addon()
end
function me() return GoldSplitDB.chars[PNAME .. " " .. PSUR .. " - PvP"] end
function frame(name) for _, fr in ipairs(FRAMES) do if fr.frameName == name then return fr end end end
function kill(name, id, len) fire("ENCOUNTER_START", id, name, 1, 5); advance(len or 20); fire("ENCOUNTER_END", id, name, 1, 5, 1) end
function enter() INSIDE = true; fire("PLAYER_ENTERING_WORLD"); advance(3) end
function leave() INSIDE = false; fire("PLAYER_ENTERING_WORLD"); advance(3) end
function slash(c) SlashCmdList["GOLDSPLIT"](c) end
function chatHas(pat, from) for i = (from or 1), #CHAT do if CHAT[i]:find(pat) then return CHAT[i] end end end
function rows(sp)
  local out = {}
  for i = 1, 12 do local r = sp.rows[i]; if r.name.text and r.name.text ~= "" then out[#out + 1] = strip(r.name.text) .. " [" .. strip(r.delta.text) .. "] " .. strip(r.time.text) end end
  return table.concat(out, " | ")
end
function done(tag)
  local le = GoldSplitDB and GoldSplitDB.lastError
  check(le == nil, tag .. ": no lastError", le and (tostring(le.where) .. ": " .. tostring(le.err)))
  print(string.format("%s: %d passed, %d failed", tag, PASS, FAIL))
end
