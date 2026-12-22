-- Where to go next, from QuestieDB's public API (LibQuestieDB) and Blizzard's map API alone:
-- never QuestieLoader, never Questie's code or data copied in. Ported from MeioFlareQuestie
-- (ours, MIT). Without QuestieDB every answer is nil and the tracker falls back to Blizzard.
local _, ns = ...

local D = {}
ns.D = D
local issecret = issecretvalue or function() return false end

-- fields used: name, spawns, finishedBy, objectives, triggerEnd, sourceItemId,
-- requiredSourceItems, npcDrops, objectDrops, vendors, friendlyToFaction, nextQuestInChain;
-- support tables ZoneDB and QuestXP
local CONTRACT = 4
-- added to a spot's distance when it is on another continent or in an instance
local OTHER_PLACE = 500000
D.OTHER_PLACE = OTHER_PLACE

local function QDB()
  local lib = rawget(_G, "LibQuestieDB")
  if type(lib) ~= "table" or type(lib.RequireContract) ~= "function" then return nil end
  local ok, fits = pcall(lib.RequireContract, CONTRACT)
  return ok and fits and lib or nil
end
D.Available = function() return QDB() ~= nil end

-- the database is static, and each read of a table field builds a fresh copy: keep them
local fieldCache = {}
local function Field(kind, id, key)
  local lib = QDB()
  local entity = lib and lib[kind]
  if not (type(id) == "number" and type(entity) == "table" and entity.Get) then return nil end
  local cacheKey = kind .. id .. key
  local v = fieldCache[cacheKey]
  if v ~= nil then return v or nil end
  local ok
  ok, v = pcall(entity.Get, id, key)
  if not ok then return nil end
  fieldCache[cacheKey] = v == nil and false or v
  return v
end
D.Field = Field

function D.Known(questID) return Field("Quest", questID, "name") ~= nil end

local function Support(name)
  local lib = QDB()
  local get = lib and type(lib.Support) == "table" and lib.Support.Get
  if not get then return nil end
  local ok, data = pcall(get, name)
  return ok and type(data) == "table" and data or nil
end

-- stored as "return { ... }" source, decoded on first use
local function Decode(value)
  if type(value) == "table" then return value end
  if type(value) ~= "string" then return nil end
  local chunk = loadstring(value)
  local ok, t = pcall(chunk or error)
  return ok and type(t) == "table" and t or nil
end

local zoneMaps
local function ZoneMaps()
  if zoneMaps then return zoneMaps end
  local zone = Support("ZoneDB")
  local private = zone and zone.private
  if type(private) ~= "table" then return nil end
  local function Merged(base, override)
    local t = {}
    for k, v in pairs(Decode(base) or {}) do t[k] = v end
    for k, v in pairs(Decode(override) or {}) do t[k] = v end
    return t
  end
  zoneMaps = {
    areaToMap = Merged(private.areaIdToUiMapId, private.areaIdToUiMapIdOverride),
    mapToArea = Merged(private.uiMapIdToAreaId, private.uiMapIdToAreaIdOverride),
    dungeons = type(private.dungeons) == "table" and private.dungeons or {},
  }
  return zoneMaps
end

local function UiMapOf(areaID)
  local maps = ZoneMaps()
  return maps and areaID and maps.areaToMap[areaID] or nil
end
D.UiMapOf = UiMapOf

function D.PlayerAreaID()
  local maps, mapID = ZoneMaps(), C_Map.GetBestMapForUnit("player")
  return maps and mapID and maps.mapToArea[mapID] or nil
end

function D.ZoneName(areaID)
  if not areaID then return nil end
  local name = C_Map.GetAreaInfo(areaID)
  if name and name ~= "" then return name end
  local mapID = UiMapOf(areaID)
  local info = mapID and C_Map.GetMapInfo(mapID)
  return info and info.name ~= "" and info.name or nil
end

-- a map's place in world yards, as HereBeDragons works it out (Forever has Classic's maps:
-- no continent transforms)
local mapRects = {}
local function MapRect(mapID)
  local r = mapRects[mapID]
  if r ~= nil then return r or nil end
  r = false
  local ok, instance, center = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(0.5, 0.5))
  if ok and center then
    local w, h
    if C_Map.GetMapWorldSize then w, h = C_Map.GetMapWorldSize(mapID) end
    if not (w and w > 0) then
      local _, topLeft = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
      if topLeft then
        local top, left = topLeft:GetXY()
        local bottom, right = center:GetXY()
        w, h = (left - right) * 2, (top - bottom) * 2
      end
    end
    if w and h and w > 0 and h > 0 then
      local top, left = center:GetXY()
      r = { w = w, h = h, left = left + w / 2, top = top + h / 2, instance = instance }
    end
  end
  mapRects[mapID] = r
  return r or nil
end

-- world x, y, instance of a spot in a zone's 0-100 coordinates
local function SpotWorld(areaID, x, y)
  local mapID = UiMapOf(areaID)
  local r = mapID and MapRect(mapID)
  if not r then return nil end
  return r.left - r.w * x / 100, r.top - r.h * y / 100, r.instance
end

local function PlayerWorld()
  local y, x, _, instance = UnitPosition("player")
  if x and y and not issecret(x) then return x, y, instance end
end

--------------------------------------------------
-- Where a quest goes next: spawns of the objectives the log doesn't show finished, or of
-- the turn-in NPCs once the quest is complete
--------------------------------------------------
local function Friendly(npcID)
  local side = Field("Npc", npcID, "friendlyToFaction")
  -- as Questie reads it: no side is friendly to both
  if not side or side == "AH" then return true end
  local mine = UnitFactionGroup("player")
  return (side == "A" and mine == "Alliance") or (side == "H" and mine == "Horde")
end

-- fn(areaID, x, y) for each spot of spawns ({ [areaID] = { {x, y}, ... } }, 0-100); a spawn
-- inside a dungeon gives the dungeon's entrances
local function EachSpot(spawns, fn)
  if type(spawns) ~= "table" then return end
  local maps = ZoneMaps()
  for areaID, list in pairs(spawns) do
    for _, s in ipairs(type(list) == "table" and list or {}) do
      if s[1] == -1 or s[2] == -1 then
        local dungeon = maps and maps.dungeons[areaID]
        for _, at in ipairs(dungeon and dungeon[4] or {}) do fn(at[1], at[2], at[3]) end
      elseif s[1] and s[2] then
        fn(areaID, s[1], s[2])
      end
    end
  end
end
D.EachSpot = EachSpot

-- the log's objective line naming one of the names, or nil. The shortest that does: "Young
-- Night Web Spider slain" names the Night Web Spider too
local function LogLine(blizz, ...)
  local best, shortest
  for _, o in ipairs(blizz) do
    local text = type(o.text) == "string" and not issecret(o.text) and o.text:lower()
    local size = text and #text:gsub("%d", "")
    if text then
      for i = 1, select("#", ...) do
        local name = select(i, ...)
        if type(name) == "string" and name ~= "" and text:find(name:lower(), 1, true) then
          if not best or size < shortest then best, shortest = o, size end
          break
        end
      end
    end
  end
  return best
end

-- { { kind, name, spawns, line, how, id, idType }, ... }: kind "slay", "loot", "object",
-- "event" or "turnin"; line the log's objective ({ text, finished }), nil for a turn-in or one
-- the log doesn't name; how as kind but loot split into "drop", "vendor" and "container";
-- idType "npc" or "object" (Wowhead's words), nil for an event
local function Groups(questID)
  local out = {}
  if not QDB() then return out end
  local function Add(kind, name, spawns, line, how, id, idType)
    if name and type(spawns) == "table" then
      out[#out + 1] = { kind = kind, name = name, spawns = spawns, line = line,
        how = how or kind, id = id, idType = idType }
    end
  end
  -- friendly: only NPCs the player can talk to (turn-ins, vendors), as Questie picks them
  local function Npc(kind, npcID, friendly, line, how)
    if friendly and not Friendly(npcID) then return end
    Add(kind, Field("Npc", npcID, "name"), Field("Npc", npcID, "spawns"), line, how, npcID,
      "npc")
  end
  local function Object(kind, objectID, line, how)
    Add(kind, Field("Object", objectID, "name"), Field("Object", objectID, "spawns"), line,
      how, objectID, "object")
  end
  if C_QuestLog.IsComplete(questID) then
    local by = Field("Quest", questID, "finishedBy")
    for _, id in ipairs(type(by) == "table" and by[1] or {}) do Npc("turnin", id, true) end
    for _, id in ipairs(type(by) == "table" and by[2] or {}) do Object("turnin", id) end
    return out
  end
  local objectives = Field("Quest", questID, "objectives")
  objectives = type(objectives) == "table" and objectives or {}
  local blizz = C_QuestLog.GetQuestObjectives(questID) or {}
  local function Pending(kind, id, extra)
    local line = LogLine(blizz, Field(kind, id, "name"), extra)
    if not (line and line.finished) then return line or false end
  end
  for _, e in ipairs(objectives[1] or {}) do
    local line = Pending("Npc", e[1], e[2])
    if line ~= nil then Npc("slay", e[1], false, line or nil) end
  end
  for _, e in ipairs(objectives[2] or {}) do
    local line = Pending("Object", e[1], e[2])
    if line ~= nil then Object("object", e[1], line or nil) end
  end
  for _, e in ipairs(objectives[3] or {}) do
    local itemID = e[1]
    local line = Pending("Item", itemID, e[2])
    if line ~= nil then
      line = line or nil
      for _, id in ipairs(Field("Item", itemID, "npcDrops") or {}) do
        Npc("loot", id, false, line, "drop")
      end
      for _, id in ipairs(Field("Item", itemID, "vendors") or {}) do
        Npc("loot", id, true, line, "vendor")
      end
      for _, id in ipairs(Field("Item", itemID, "objectDrops") or {}) do
        Object("loot", id, line, "container")
      end
    end
  end
  -- "explore": text and spots
  local trigger = Field("Quest", questID, "triggerEnd")
  if type(trigger) == "table" then
    local line = LogLine(blizz, trigger[1])
    if not (line and line.finished) then Add("event", trigger[1], trigger[2], line) end
  end
  return out
end
D.Groups = Groups
D.LogLine = LogLine
D.Friendly = Friendly

-- best: { spawn, zone, name, dist }. Without a player position (instances) the first spot
-- found wins, with no distance.
local function Search(questID)
  if not QDB() then return nil end
  local best = {}
  local px, py, pi = PlayerWorld()
  for _, g in ipairs(Groups(questID)) do
    EachSpot(g.spawns, function(areaID, x, y)
      local wx, wy, wi = SpotWorld(areaID, x, y)
      local dist
      if wx and px then
        dist = math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2)
        if wi ~= pi then dist = OTHER_PLACE + dist * 100 end
      end
      if not best.name or (dist and (not best.dist or dist < best.dist)) then
        best.spawn, best.zone, best.name, best.dist = { x, y }, areaID, g.name, dist
      end
    end)
  end
  return best
end

-- a spot (zone 0-100) on a map (0-1), or nil when it falls outside it or in another place
function D.MapPos(mapID, areaID, x, y)
  if UiMapOf(areaID) == mapID then return x / 100, y / 100 end
  local wx, wy, wi = SpotWorld(areaID, x, y)
  local r = wx and MapRect(mapID)
  if not r or r.instance ~= wi then return nil end
  local nx, ny = (r.left - wx) / r.w, (r.top - wy) / r.h
  if nx < 0 or nx > 1 or ny < 0 or ny > 1 then return nil end
  return nx, ny
end

-- world x, y, instance of a spot, for the minimap
D.SpotWorld = SpotWorld
D.PlayerWorld = PlayerWorld

-- the render, the item key and the tooltip all ask within a second: one search per quest
local TTL = 1
local cache = {}

-- { spawn, zone, name, dist (yards, nil when unknown) } of where to go next, or nil
function D.Nearest(questID)
  local now = GetTime()
  local hit = cache[questID]
  if hit and now - hit.t < TTL then return hit.best end
  local ok, best = pcall(Search, questID)
  best = ok and best and best.name and best or nil
  cache[questID] = { best = best, t = now }
  return best
end

--------------------------------------------------
-- Who drops a quest item, for the target buttons
--------------------------------------------------
-- hostile to the player: no side, or the other one ("AH" is friendly to both)
local function Hostile(npcID)
  local side = Field("Npc", npcID, "friendlyToFaction")
  if not side then return true end
  if side == "AH" then return false end
  local mine = UnitFactionGroup("player")
  return not ((side == "A" and mine == "Alliance") or (side == "H" and mine == "Horde"))
end

-- yards from the player to an NPC's nearest spawn; nil without a position or spawns
local function NpcDistance(npcID, px, py, pi)
  if not px then return nil end
  local best
  EachSpot(Field("Npc", npcID, "spawns"), function(areaID, x, y)
    local wx, wy, wi = SpotWorld(areaID, x, y)
    if wx then
      local dist = math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2)
      if wi ~= pi then dist = OTHER_PLACE + dist * 100 end
      if not best or dist < best then best = dist end
    end
  end)
  return best
end

-- { { name, npcID, dist }, ... } of the hostile NPCs dropping the item a log objective
-- ({ text }) asks for, nearest first (QuestieDB's order without a position); {} when
-- QuestieDB doesn't know it
function D.Droppers(questID, objective)
  local out = {}
  local text = objective and objective.text
  if not QDB() or type(text) ~= "string" or issecret(text) then return out end
  text = text:lower()
  local objectives = Field("Quest", questID, "objectives")
  local itemID
  for _, e in ipairs(type(objectives) == "table" and objectives[3] or {}) do
    local name = Field("Item", e[1], "name")
    if type(name) == "string" and name ~= "" and text:find(name:lower(), 1, true) then
      itemID = e[1]
      break
    end
  end
  local px, py, pi = PlayerWorld()
  for i, npcID in ipairs(itemID and Field("Item", itemID, "npcDrops") or {}) do
    local name = Field("Npc", npcID, "name")
    if type(name) == "string" and Hostile(npcID) then
      out[#out + 1] = { name = name, npcID = npcID, dist = NpcDistance(npcID, px, py, pi),
        order = i }
    end
  end
  table.sort(out, function(a, b)
    if a.dist and b.dist then return a.dist < b.dist end
    if a.dist or b.dist then return a.dist ~= nil end
    return a.order < b.order
  end)
  return out
end

-- yards for a line, nil when unknown or in another place
function D.Yards(dist)
  if not dist or dist >= OTHER_PLACE then return nil end
  dist = math.floor(dist + 0.5)
  if dist < 1000 then return ("%d yd"):format(dist) end
  return ("%.1fk yd"):format(dist / 1000)
end

-- HereBeDragons' angles, anticlockwise from north as GetPlayerFacing's
local COMPASS = { "N", "NW", "W", "SW", "S", "SE", "E", "NE" }
function D.Compass(spawn, areaID)
  if not (spawn and spawn[1] and spawn[1] >= 0) then return nil end
  local px, py, pi = PlayerWorld()
  local x, y, i = SpotWorld(areaID, spawn[1], spawn[2])
  if not (px and x) or pi ~= i then return nil end
  local angle = math.atan2(-(x - px), y - py)
  angle = angle > 0 and (2 * math.pi - angle) or -angle
  return COMPASS[math.floor((angle + math.pi / 8) / (math.pi / 4)) % 8 + 1]
end

--------------------------------------------------
-- Quest items: the log's own (GetQuestLogSpecialItemInfo), else one Questie knows the quest
-- uses that is in the bags and can be used or worn (as Questie's tracker picks them)
--------------------------------------------------
local function Usable(itemID)
  if type(itemID) ~= "number" or C_Item.GetItemCount(itemID) == 0 then return false end
  local spell = (C_Item.GetItemSpell or GetItemSpell)(itemID)
  return spell ~= nil or (C_Item.IsEquippableItem or IsEquippableItem)(itemID) and true or false
end

local function QuestieItem(questID)
  local candidates = { Field("Quest", questID, "sourceItemId") }
  for _, id in ipairs(Field("Quest", questID, "requiredSourceItems") or {}) do
    candidates[#candidates + 1] = id
  end
  local objectives = Field("Quest", questID, "objectives")
  for _, e in ipairs(type(objectives) == "table" and objectives[3] or {}) do
    candidates[#candidates + 1] = e[1]
  end
  for _, itemID in ipairs(candidates) do
    if Usable(itemID) then return itemID end
  end
end

-- itemID, texture, charges, fromLog for the quest at logIndex, or nil. A complete quest keeps
-- only a log item the log says to show then.
function D.QuestItem(logIndex, questID)
  local link, texture, charges, showWhenComplete = GetQuestLogSpecialItemInfo(logIndex)
  local complete = C_QuestLog.IsComplete(questID)
  local id = link and tonumber(link:match("item:(%d+)"))
  if id then
    if complete and not showWhenComplete then return nil end
    return id, texture, charges, true
  end
  if complete then return nil end
  id = QuestieItem(questID)
  if id then return id, C_Item.GetItemIconByID(id), C_Item.GetItemCount(id), false end
end

--------------------------------------------------
-- Quest chains: the next quest, how many follow, and the XP left in them
--------------------------------------------------
-- QuestieDB's base XP adjusted as Questie does: less for a quest below the player's level,
-- none at the level cap (XP buffs left out)
local function QuestXP(questID)
  local support = Support("QuestXP")
  local entry = support and type(support.db) == "table" and support.db[questID]
  local questLevel, xp = entry and entry[1], entry and entry[2]
  if not (questLevel and xp and questLevel > 0 and xp > 0) then return 0 end
  local level = UnitLevel("player")
  if level >= GetMaxPlayerLevel() then return 0 end
  xp = xp * math.max(1, math.min(10, 2 * (questLevel - level) + 20)) / 10
  local floor = math.floor
  if xp <= 100 then
    xp = 5 * floor((xp + 2) / 5)
  elseif xp <= 500 then
    xp = 10 * floor((xp + 5) / 10)
  elseif xp <= 1000 then
    xp = 25 * floor((xp + 12) / 25)
  else
    xp = 50 * floor((xp + 25) / 50)
  end
  return floor(xp)
end

-- name of the next quest, how many follow this one, XP of this one and those; nil if none
local CHAIN_MAX = 40
function D.Chain(questID)
  local nextID = Field("Quest", questID, "nextQuestInChain")
  if not (type(nextID) == "number" and nextID > 0) then return nil end
  local xp, count, seen, id = QuestXP(questID), 0, { [questID] = true }, nextID
  while id and id > 0 and not seen[id] and count < CHAIN_MAX do
    seen[id] = true
    count = count + 1
    xp = xp + QuestXP(id)
    id = Field("Quest", id, "nextQuestInChain")
  end
  return Field("Quest", nextID, "name"), count, xp
end
