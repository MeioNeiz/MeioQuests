-- Quests the character can pick up now, at their givers: a scan of every quest in QuestieDB
-- (race, class, level, prerequisites, exclusives), spread over frames on first need and
-- redone when a quest is taken or handed in or on a level up. Ideas from Questie's
-- availability rules; none of its code or data. Its blacklist of unobtainable quests isn't
-- in QuestieDB, so the skip rules below are our own and catch most of it by kind.
local _, ns = ...
local D = ns.D
local A = {}
ns.A = A

local PER_FRAME = 250
-- holiday, seasonal-realm and event sorts: off the map while no event shows its quests.
-- -284 "special": Children's Week orphans, CLUCK! and the like, given only after an emote,
-- an event or an item
local HIDDEN_SORT = {}
for _, id in ipairs({ -1000, -404, -402, -378, -376, -375, -374, -370, -369, -368, -366, -365,
  -364, -662, -644, -641, -284, -41, -22, -21 }) do
  HIDDEN_SORT[id] = true
end
local FISHING, REPEATABLE = -101, 1
-- givers whose quests don't start at them: Season of Discovery's Nightmare Incursion field
-- captains (not on Forever), and librarians who only take in books found in the world
local INCURSION = { [221471] = true, [221479] = true, [221480] = true }
local LIBRARIAN = { [211033] = true, [211022] = true, [5497] = true }
local CHEAP = { "requiredLevel", "requiredMaxLevel", "requiredRaces", "requiredClasses",
  "zoneOrSort", "requiredSkill", "questLevel", "specialFlags" }
local REST = { "name", "startedBy", "preQuestGroup", "preQuestSingle", "exclusiveTo",
  "requiredMinRep", "requiredMaxRep", "breadcrumbForQuestId", "availableUntilCompleted",
  "disabledByQuest", "availableStartingWith" }

local list -- { { questID, title, level, starters }, ... } once built
local building, dirty
local listeners = {}

local function Lib()
  local lib = rawget(_G, "LibQuestieDB")
  return D.Available() and lib or nil
end

local function Completed()
  if C_QuestLog.GetAllCompletedQuestIDs then
    local done = {}
    for _, id in ipairs(C_QuestLog.GetAllCompletedQuestIDs() or {}) do done[id] = true end
    return function(id) return done[id] == true end
  end
  local flagged = C_QuestLog.IsQuestFlaggedCompleted
  return function(id) return flagged and flagged(id) == true or false end
end

local function InLog()
  local log = {}
  for _, q in ipairs(ns.P.LogQuests()) do log[q.questID] = true end
  return log
end

-- profession skill by skill line, where the client says
local function Skills()
  if not (GetProfessions and GetProfessionInfo) then return nil end
  local out = {}
  for _, index in pairs({ GetProfessions() }) do
    local _, _, rank, _, _, _, line = GetProfessionInfo(index)
    if line then out[line] = rank or 0 end
  end
  return out
end

local function Standing(factionID)
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local data = C_Reputation.GetFactionDataByID(factionID)
    return data and data.currentStanding
  end
  if GetFactionInfoByID then return select(6, GetFactionInfoByID(factionID)) end
end

local function Me()
  local lib = Lib()
  local enum = lib and lib.Enum or {}
  local _, classFile = UnitClass("player")
  local _, _, raceID = UnitRace("player")
  return {
    level = UnitLevel("player") or 1,
    race = enum.raceMaskById and enum.raceMaskById[raceID],
    class = enum.classKeys and classFile and enum.classKeys[classFile],
    done = Completed(),
    log = InLog(),
    skills = Skills(),
  }
end

local function Fits(mask, mine)
  if not mask or mask == 0 or not mine then return true end
  return bit.band(mask, mine) ~= 0
end

local function AnyOf(ids, test)
  for _, id in ipairs(type(ids) == "table" and ids or {}) do
    if test(id) then return true end
  end
  return false
end

local function Cheap(v, me)
  local req, max, races, classes, sort, skill = v[1], v[2], v[3], v[4], v[5], v[6]
  if (req or 0) > me.level or (max and max > 0 and me.level > max) then return false end
  if not (Fits(races, me.race) and Fits(classes, me.class)) then return false end
  if sort and HIDDEN_SORT[sort] then return false end
  -- the weekly fishing tournament's
  if sort == FISHING and bit.band(v[8] or 0, REPEATABLE) ~= 0 then return false end
  if type(skill) == "table" and skill[1] then
    local have = me.skills and me.skills[skill[1]]
    if not have or have < (skill[2] or 0) then return false end
  end
  return true
end

-- a quest that really starts at its givers: not unfinished ("<NYI> ...", "[PH] ..."), not
-- started by an item (its tooltip says so), not an Incursion mission or a book hand-in
local function Givable(name, starters)
  if type(name) == "string" and name:find("^[<%[]") then return false end
  if type(starters[3]) == "table" and starters[3][1] then return false end
  for _, npc in ipairs(starters[1] or {}) do
    if INCURSION[npc] or (LIBRARIAN[npc] and starters[2]) then return false end
  end
  return true
end

local function Rest(id, v, me)
  local done, log = me.done, me.log
  local function Gone(q) return done(q) or log[q] end
  local _, starters, group, single, exclusive, minRep, maxRep = unpack(v, 1, 7)
  -- quest IDs default to 0 when unset
  local function Id(x) return type(x) == "number" and x > 0 and x or nil end
  local breadcrumbFor, until_, disabledBy, startingWith = Id(v[8]), Id(v[9]), Id(v[10]), Id(v[11])
  if type(starters) ~= "table" or not (starters[1] or starters[2]) then return false end
  if not Givable(v[1], starters) then return false end
  if type(group) == "table" then
    for _, q in ipairs(group) do
      if not done(q) then return false end
    end
  end
  if type(single) == "table" and #single > 0 and not AnyOf(single, done) then return false end
  if AnyOf(exclusive, Gone) then return false end
  if breadcrumbFor and Gone(breadcrumbFor) then return false end
  if until_ and done(until_) then return false end
  if disabledBy and log[disabledBy] then return false end
  if startingWith and not Gone(startingWith) then return false end
  if type(minRep) == "table" and minRep[1] then
    local s = Standing(minRep[1])
    if not s or s < (minRep[2] or 0) then return false end
  end
  if type(maxRep) == "table" and maxRep[1] then
    local s = Standing(maxRep[1])
    if s and s >= (maxRep[2] or 0) then return false end
  end
  return not done(id) and not log[id]
end

local function Notify()
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok then geterrorhandler()(err) end
  end
end

local function Scan()
  local lib = Lib()
  local ids = lib and lib.Quest.GetAllIds and lib.Quest.GetAllIds() or {}
  local me, out = Me(), {}
  for i, id in ipairs(ids) do
    local v = lib.Quest.GetAll(id, CHEAP)
    if v and Cheap(v, me) then
      local r = lib.Quest.GetAll(id, REST)
      if r and Rest(id, r, me) then
        out[#out + 1] = { questID = id, title = r[1], level = v[7] or 0, starters = r[2] }
      end
    end
    if i % PER_FRAME == 0 then coroutine.yield() end
  end
  return out
end

local function Build()
  if building then
    dirty = true
    return
  end
  building = coroutine.create(Scan)
  local driver = CreateFrame("Frame")
  driver:SetScript("OnUpdate", function(self)
    local ok, result = coroutine.resume(building)
    if not ok then
      geterrorhandler()(result)
    elseif coroutine.status(building) ~= "dead" then
      return
    else
      list = result
    end
    self:SetScript("OnUpdate", nil)
    building = nil
    if dirty then
      dirty = false
      Build()
    else
      Notify()
    end
  end)
end

-- the list, or nil while it builds (fn listeners hear when it's ready)
function A.List()
  if not list and not building and Lib() then Build() end
  return list
end

function A.OnReady(fn) listeners[#listeners + 1] = fn end

-- quest taken, handed in or abandoned, or a level up: scan again only if one was asked for
function A.Invalidate()
  if list or building then
    if building then dirty = true else Build() end
  end
end

local function Trivial(level, me)
  local range = UnitQuestTrivialLevelRange and UnitQuestTrivialLevelRange("player")
  if type(range) ~= "number" then range = 8 end
  return level > 0 and level < me - range
end

-- one quest now, by the list's rules; nil without QuestieDB or for a quest it doesn't know
function A.IsAvailable(questID)
  local lib = Lib()
  if not (lib and type(questID) == "number" and D.Known(questID)) then return nil end
  local me = Me()
  local v = lib.Quest.GetAll(questID, CHEAP)
  if not (v and Cheap(v, me)) then return false end
  local r = lib.Quest.GetAll(questID, REST)
  return r ~= nil and Rest(questID, r, me)
end

local function OnMap(spawns, uiMapID)
  for areaID in pairs(type(spawns) == "table" and spawns or {}) do
    if D.UiMapOf(areaID) == uiMapID then return true end
  end
  return false
end

local function GivenOn(q, uiMapID)
  for _, npc in ipairs(q.starters[1] or {}) do
    if D.Friendly(npc) and OnMap(D.Field("Npc", npc, "spawns"), uiMapID) then return true end
  end
  for _, object in ipairs(q.starters[2] or {}) do
    if OnMap(D.Field("Object", object, "spawns"), uiMapID) then return true end
  end
  return false
end

-- the list's quests a giver friendly to you hands out on uiMapID; greys at level left out
-- when level is given. nil while the list builds
function A.InZone(uiMapID, level)
  local quests = A.List()
  if not quests then return nil end
  local out, log, done = {}, InLog(), Completed()
  for _, q in ipairs(quests) do
    local id = q.questID
    if not (log[id] or done(id) or (level and Trivial(q.level, level))) and GivenOn(q, uiMapID) then
      out[#out + 1] = q
    end
  end
  return out
end

--------------------------------------------------
-- Givers you talked to: quests they didn't offer leave the map (Questie's
-- unavailableQuestsDeterminedByTalking). Per character until a level up or any turn-in,
-- which can unlock them
--------------------------------------------------
local function TalkedOut()
  local char = ns.char
  if not char then return {} end
  local t = char.talkedOut
  local me = UnitLevel("player") or 0
  if type(t) ~= "table" or t.level ~= me then
    t = { level = me, quests = {} }
    char.talkedOut = t
  end
  return t.quests
end

local function Starts(q, kind, id)
  for _, s in ipairs(q.starters[kind == "GameObject" and 2 or 1] or {}) do
    if s == id then return true end
  end
  return false
end

-- offered: { [questID] = true } the giver shows now; an unreadable list records nothing
local function Talked(offered)
  local guid = UnitGUID("npc")
  if not (guid and list) then return end
  local kind, _, _, _, _, id = strsplit("-", guid)
  id = tonumber(id)
  if not (id and (kind == "Creature" or kind == "GameObject")) then return end
  local out, log, me = TalkedOut(), InLog(), UnitLevel("player") or 1
  local changed = false
  for _, q in ipairs(list) do
    local qid = q.questID
    -- greys can be left out of gossip by the trivial quest tracking: never judge those
    if not (offered[qid] or log[qid] or out[qid] or Trivial(q.level, me))
      and Starts(q, kind, id) then
      out[qid], changed = true, true
    end
  end
  if changed then
    ns.P.Refresh()
    ns.M.Refresh()
  end
end

local function Offered()
  local offered = {}
  if C_GossipInfo and C_GossipInfo.GetAvailableQuests then
    for _, q in ipairs(C_GossipInfo.GetAvailableQuests() or {}) do
      if not q.questID then return end
      offered[q.questID] = true
    end
  end
  return offered
end

local talk = CreateFrame("Frame")
local listed -- the GUID of the last giver that showed a list
for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_TURNED_IN" }) do
  pcall(talk.RegisterEvent, talk, e)
end
talk:SetScript("OnEvent", function(_, event)
  if event == "QUEST_TURNED_IN" then
    if ns.char and type(ns.char.talkedOut) == "table" then ns.char.talkedOut.quests = {} end
    return
  end
  local offered
  local guid = UnitGUID("npc")
  if canaccessvalue and not canaccessvalue(guid) then return end
  if event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then
    listed = guid
  elseif guid == nil or guid == listed then
    -- a quest picked from that giver's list: the list already said what it offers
    return
  else
    listed = nil
  end
  if event == "GOSSIP_SHOW" then
    offered = Offered()
  elseif event == "QUEST_GREETING" then
    offered = {}
    for i = 1, GetNumAvailableQuests and GetNumAvailableQuests() or 0 do
      local id = GetAvailableQuestInfo and select(5, GetAvailableQuestInfo(i))
      if type(id) ~= "number" then return end
      offered[id] = true
    end
  else
    -- one quest straight to its text; a shared quest comes from a player and is skipped
    local id = GetQuestID and GetQuestID()
    if not (id and id > 0) then return end
    offered = { [id] = true }
  end
  if offered then Talked(offered) end
end)

-- { kind = "available", questID, title, level, trivial, name, spawns } per giver
function A.Groups()
  local out = {}
  local quests = A.List()
  if not quests then return out end
  local log, me, talked = InLog(), UnitLevel("player") or 1, TalkedOut()
  for _, q in ipairs(quests) do
    if not (log[q.questID] or talked[q.questID]) then
      local trivial = Trivial(q.level, me)
      for _, npc in ipairs(q.starters[1] or {}) do
        if D.Friendly(npc) then
          out[#out + 1] = { kind = "available", questID = q.questID, title = q.title,
            level = q.level, trivial = trivial, name = D.Field("Npc", npc, "name"),
            spawns = D.Field("Npc", npc, "spawns") }
        end
      end
      for _, object in ipairs(q.starters[2] or {}) do
        out[#out + 1] = { kind = "available", questID = q.questID, title = q.title,
          level = q.level, trivial = trivial, name = D.Field("Object", object, "name"),
          spawns = D.Field("Object", object, "spawns") }
      end
    end
  end
  return out
end
