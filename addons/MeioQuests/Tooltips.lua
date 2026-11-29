-- Quest lines on mob, object and item tooltips: which quests in the log want this mob
-- killed, this object used, an item dropped from either, or ask for this item, with the
-- log's progress; and the quest an item starts. From QuestieDB (npc and item IDs, drop
-- sources; objects by name, as their tooltips carry no ID); without it, mobs and items by
-- name from the log's objective text.
local _, ns = ...

local MAX_QUESTS = 3
local MUTED = "|cff999999"
local DONE = { 0.5, 0.5, 0.5 }
local issecret = issecretvalue or function() return false end

local TT = { dirty = true }
ns.TT = TT

------------------------------------------------------------------------------ drop luck
-- MeioStats counts kills and drops of quest items and weighs them against Questie's drop
-- rates; we only show its answer, under the item's objective
local MIN_KILLS = 3
local VERDICT = {
  ["very lucky"] = { 0.5, 1, 0.5 }, lucky = { 0.5, 1, 0.5 },
  ["very unlucky"] = { 1, 0.5, 0.5 }, unlucky = { 1, 0.5, 0.5 },
}

function TT.Luck(itemID, minKills)
  local S = rawget(_G, "MeioStats")
  local L = type(S) == "table" and type(S.Loot) == "table" and S.Loot
  if not (L and type(L.Luck) == "function" and type(itemID) == "number") then
    return nil
  end
  local ok, luck = pcall(L.Luck, itemID)
  if not ok or type(luck) ~= "table" then return nil end
  local kills = luck.kills
  if type(kills) ~= "number" then return nil end
  return kills >= (minKills or MIN_KILLS) and luck or nil
end

-- "8 from 23 kills (~16 expected), unlucky" and its colour
function TT.LuckText(luck)
  local text = ("%d from %d kill%s (~%s expected), %s"):format(luck.drops, luck.kills,
    luck.kills == 1 and "" or "s", luck.expected < 2 and ("%.1f"):format(luck.expected)
      or math.floor(luck.expected + 0.5),
    luck.verdict)
  local c = VERDICT[luck.verdict] or { 1, 1, 1 }
  return text, c[1], c[2], c[3]
end

-- Shift: "Unluckier than 85% of players" (from the exact odds)
function TT.LuckDetail(luck)
  if luck.drops < luck.expected then
    local pct = math.floor((1 - luck.bottom) * 100 + 0.5)
    return ("Unluckier than %d%% of players"):format(pct)
  elseif luck.drops > luck.expected then
    return ("Luckier than %d%% of players"):format(math.floor((1 - luck.top) * 100 + 0.5))
  end
end

local function AddLuck(tt, itemID, indent)
  local luck = TT.Luck(itemID)
  if not luck then return end
  local text, r, g, b = TT.LuckText(luck)
  tt:AddLine(indent .. "Drops: " .. text, r, g, b)
  local detail = IsShiftKeyDown() and TT.LuckDetail(luck)
  if detail then tt:AddLine(indent .. MUTED .. detail .. " (Meio Stats' loot luck)|r") end
end
TT.AddLuck = AddLuck

-- byNpc[npcID], byName[mob name], byObject[object name], byItem[itemID],
-- byItemName[item name]:
-- { questID = { title, level, lines = { objective, ... } }, order = { questID, ... } }
local index

local function Bucket(map, key)
  local b = map[key]
  if not b then
    b = { order = {} }
    map[key] = b
  end
  return b
end

local function Put(map, key, q, line)
  if key == nil then return end
  local b = Bucket(map, key)
  local e = b[q.id]
  if not e then
    e = { title = q.title, level = q.level, lines = {} }
    b[q.id] = e
    b.order[#b.order + 1] = q.id
  end
  for _, l in ipairs(e.lines) do if l == line then return end end
  e.lines[#e.lines + 1] = line
end

local function Build()
  local D, T = ns.D, ns.T
  -- itemOf[objective line] = the quest item it counts
  index = { byNpc = {}, byName = {}, byObject = {}, byItem = {}, byItemName = {},
    itemOf = {} }
  local function PutObject(objectID, q, line)
    local name = D.Field("Object", objectID, "name")
    if type(name) == "string" then Put(index.byObject, name:lower(), q, line) end
  end
  for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
    local info = C_QuestLog.GetInfo(i)
    local id = info and not info.isHeader and info.questID
    if id and id > 0 then
      local q = { id = id, title = info.title, level = info.level }
      local blizz = C_QuestLog.GetQuestObjectives(id) or {}
      for _, o in ipairs(blizz) do
        if o.type == "monster" then
          local name = T.MobName(o)
          Put(index.byName, name and name:lower(), q, o)
        elseif o.type == "item" then
          local name = T.ItemName(o)
          Put(index.byItemName, name and name:lower(), q, o)
        end
      end
      local objectives = D.Known(id) and D.Field("Quest", id, "objectives")
      if type(objectives) == "table" then
        for _, e in ipairs(objectives[1] or {}) do
          local line = D.LogLine(blizz, D.Field("Npc", e[1], "name"), e[2])
          if line then Put(index.byNpc, e[1], q, line) end
        end
        for _, e in ipairs(objectives[2] or {}) do
          local line = D.LogLine(blizz, D.Field("Object", e[1], "name"), e[2])
          if line then PutObject(e[1], q, line) end
        end
        for _, e in ipairs(objectives[3] or {}) do
          local line = D.LogLine(blizz, D.Field("Item", e[1], "name"), e[2])
          if line then
            index.itemOf[line] = e[1]
            Put(index.byItem, e[1], q, line)
            for _, npcID in ipairs(D.Field("Item", e[1], "npcDrops") or {}) do
              Put(index.byNpc, npcID, q, line)
            end
            for _, objectID in ipairs(D.Field("Item", e[1], "objectDrops") or {}) do
              PutObject(objectID, q, line)
            end
          end
        end
      end
    end
  end
  TT.dirty = false
end

function TT.Invalidate() TT.dirty = true end

local function Index()
  if TT.dirty or not index then Build() end
  return index
end

-- one bucket of the ID's and the name's quests: a quest QuestieDB lacks (new on Forever)
-- is only found by name
local function Merge(byID, byName)
  if not (byID and byName) then return byID or byName end
  local out = { order = {} }
  for _, b in ipairs({ byID, byName }) do
    for _, id in ipairs(b.order) do
      for _, line in ipairs(b[id].lines) do
        Put({ [0] = out }, 0, { id = id, title = b[id].title, level = b[id].level }, line)
      end
    end
  end
  return out
end

local function UnitBucket(unit)
  local idx = Index()
  local byID
  local guid = UnitGUID(unit)
  if guid and not issecret(guid) then
    local kind, npcID = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    byID = idx.byNpc[tonumber(npcID)]
  end
  local name = UnitName(unit)
  local byName = type(name) == "string" and not issecret(name) and idx.byName[name:lower()]
  return Merge(byID, byName or nil)
end

local function ItemBucket(itemID, name)
  local idx = Index()
  local byName = type(name) == "string" and idx.byItemName[name:lower()]
  return Merge(idx.byItem[itemID], byName or nil)
end

-- skipFinished: a mob whose objectives are done is no longer worth a line
local function AddLines(tt, b, skipFinished)
  local shown, more = 0, 0
  for _, id in ipairs(b.order) do
    local e = b[id]
    local open = {}
    for _, o in ipairs(e.lines) do
      if not (skipFinished and o.finished) then open[#open + 1] = o end
    end
    if #open > 0 then
      if shown == MAX_QUESTS then
        more = more + 1
      else
        if shown == 0 then tt:AddLine(" ") end
        shown = shown + 1
        local c = GetQuestDifficultyColor(e.level or 0)
        tt:AddLine(("[%d] %s"):format(e.level or 0, e.title or ""), c.r, c.g, c.b)
        for _, o in ipairs(open) do
          local text = type(o.text) == "string" and not issecret(o.text) and o.text or ""
          if o.finished then
            tt:AddLine("  " .. text, DONE[1], DONE[2], DONE[3])
          else
            tt:AddLine("  " .. text, 1, 1, 1)
          end
          if index.itemOf[o] then AddLuck(tt, index.itemOf[o], "    ") end
        end
      end
    end
  end
  if more > 0 then tt:AddLine(MUTED .. "and " .. more .. " more quest" .. (more > 1 and "s" or "")
    .. "|r") end
  return shown > 0
end

-- post-calls also run for blocks appended to a tooltip, and on a rebuild that kept lines:
-- once per tooltip until it is cleared
local function Fresh(tt, data)
  if tt.meioQuestsAdded then return false end
  local primary = tt.GetPrimaryTooltipData and tt:GetPrimaryTooltipData()
  if primary and data and primary ~= data then return false end
  return true
end

local function OnUnit(tt, data)
  if tt ~= GameTooltip or tt:IsForbidden() or not ns.db.tooltips or not Fresh(tt, data) then
    return
  end
  local _, unit = tt:GetUnit()
  if not unit or issecret(unit) or UnitIsPlayer(unit) then return end
  local b = UnitBucket(unit)
  if b and AddLines(tt, b, true) then
    tt.meioQuestsAdded = true
    tt:Show()
  end
end

-- a world object (chest, plant, ...): its name is the first line of the tooltip's data
local function OnObject(tt, data)
  if tt ~= GameTooltip or tt:IsForbidden() or not ns.db.tooltips or not Fresh(tt, data) then
    return
  end
  local first = type(data) == "table" and not issecret(data.lines) and type(data.lines) == "table"
    and data.lines[1]
  local name = type(first) == "table" and first.leftText
  if type(name) ~= "string" or issecret(name) or name == "" then return end
  local b = Index().byObject[name:lower()]
  if b and AddLines(tt, b, true) then
    tt.meioQuestsAdded = true
    tt:Show()
  end
end

-- the quest an item starts (QuestieDB), unless it is done or already in the log
local function StartsQuest(tt, itemID)
  local D = ns.D
  local questID = type(itemID) == "number" and D.Field("Item", itemID, "startQuest")
  if type(questID) ~= "number" or questID <= 0 then return false end
  local title = D.Field("Quest", questID, "name")
  if type(title) ~= "string" then return false end
  local level = D.Field("Quest", questID, "questLevel")
  level = type(level) == "number" and level > 0 and level or nil
  local text = level and ("[%d] %s"):format(level, title) or title
  local nf = NORMAL_FONT_COLOR
  tt:AddLine(" ")
  if C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questID) then
    tt:AddDoubleLine("Starts a quest", text .. " (done)", 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
  elseif C_QuestLog.IsOnQuest(questID) then
    tt:AddDoubleLine("Starts a quest", text .. " (in your log)", 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
  else
    local c = GetQuestDifficultyColor(level or UnitLevel("player"))
    tt:AddDoubleLine("Starts a quest", text, nf.r, nf.g, nf.b, c.r, c.g, c.b)
    local need = D.Field("Quest", questID, "requiredLevel")
    if type(need) == "number" and need > UnitLevel("player") then
      tt:AddLine("  Needs level " .. need, 1, 0.5, 0.5)
    end
  end
  return true
end

local function OnItem(tt, data)
  if tt:IsForbidden() or not ns.db.tooltips or not Fresh(tt, data) then return end
  if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
  local name, _, itemID = tt:GetItem()
  if issecret(itemID) or issecret(name) then return end
  local b = ItemBucket(itemID, name)
  local added = b and AddLines(tt, b, false)
  added = StartsQuest(tt, itemID) or added
  if added then
    tt.meioQuestsAdded = true
    tt:Show()
  end
end

-- With Questie drawing the quest lines (ours off), the luck goes on the end of its objective
-- line on mob tooltips, after the drop rate: "0/12 Pridewing Venom Sac  [40%]  7 from 39
-- kills, very unlucky". Questie adds them with plain AddLine in its own post-call, so we
-- catch the line as it lands, whichever post-call runs first.
local QUESTIE_RATE = "%%%]|r$"
local inQuestieLine = false

local function UnitNpcID(tt)
  local _, unit = tt:GetUnit()
  if not unit or issecret(unit) or UnitIsPlayer(unit) then return nil end
  local guid = UnitGUID(unit)
  if not guid or issecret(guid) then return nil end
  local kind, npcID = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(npcID)
end

-- the quest item this mob drops that the line names
local function LineItem(npcID, text)
  local b = Index().byNpc[npcID]
  if not b then return nil end
  for _, id in ipairs(b.order) do
    for _, line in ipairs(b[id].lines) do
      local itemID = index.itemOf[line]
      local name = itemID and ns.D.Field("Item", itemID, "name")
      if type(name) == "string" and text:find(name, 1, true) then return itemID end
    end
  end
end

local function OnQuestieLine(tt, text)
  if inQuestieLine or ns.db.tooltips or type(text) ~= "string" or issecret(text)
    or not text:find(QUESTIE_RATE) or tt:IsForbidden() then return end
  local npcID = UnitNpcID(tt)
  local itemID = npcID and LineItem(npcID, text)
  local luck = itemID and TT.Luck(itemID, 1)
  if not luck then return end
  local fs = _G["GameTooltipTextLeft" .. tt:NumLines()]
  if not fs then return end
  -- your own rate always; a verdict only once there are enough kills to mean something
  local judged = luck.kills >= MIN_KILLS and VERDICT[luck.verdict]
  local c = judged or { 1, 1, 1 }
  local short = ("you %d%% (%d from %d kill%s)%s"):format(
    math.floor(luck.drops / luck.kills * 100 + 0.5), luck.drops, luck.kills,
    luck.kills == 1 and "" or "s", judged and ", " .. luck.verdict or "")
  fs:SetText(("%s  |cff%02x%02x%02x%s|r"):format(text, math.floor(c[1] * 255),
    math.floor(c[2] * 255), math.floor(c[3] * 255), short))
  inQuestieLine = true
  local detail = luck.kills >= MIN_KILLS and IsShiftKeyDown() and TT.LuckDetail(luck)
  if detail then
    local expected = luck.expected < 2 and ("%.1f"):format(luck.expected)
      or math.floor(luck.expected + 0.5)
    tt:AddLine(("      %s%s, ~%s expected (Meio Stats' loot luck)|r"):format(MUTED, detail,
      expected))
  end
  tt:Show()
  inQuestieLine = false
end

function TT.Start()
  hooksecurefunc(GameTooltip, "AddLine", OnQuestieLine)
  if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum
    and Enum.TooltipDataType) then return end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnit)
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItem)
  if Enum.TooltipDataType.Object then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, OnObject)
  end
  for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
    tt:HookScript("OnTooltipCleared", function(self) self.meioQuestsAdded = nil end)
  end
end
