-- MeioQuestsAPI: quests this character can pick up now, by Available.lua's QuestieDB rules
-- (race, class, level, skill, reputation, prerequisites, exclusives). For MeioGuide's
-- "Around my level". Everything returned is a copy; nil means no QuestieDB, or the list is
-- still building (OnAvailableChanged hears when it's ready).
local _, ns = ...
local A = ns.A

local function Copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = Copy(x) end
  return t
end

local API = { version = 1 }
_G.MeioQuestsAPI = API

-- true or false now; nil without QuestieDB or for a quest it doesn't know
function API.IsAvailable(questID) return A.IsAvailable(questID) end

-- { { questID, title, level, starters = { npcIDs, objectIDs } }, ... }; the first call
-- starts the scan (spread over frames, redone on accept, turn-in and level up)
function API.GetAvailable() return Copy(A.List()) end

-- the same, given on a uiMapID by a giver friendly to you; with level, greys at that level
-- are left out
function API.AvailableInZone(uiMapID, level) return Copy(A.InZone(uiMapID, level)) end

-- fn() each time the list is made again
function API.OnAvailableChanged(fn)
  if type(fn) == "function" then A.OnReady(fn) end
end
