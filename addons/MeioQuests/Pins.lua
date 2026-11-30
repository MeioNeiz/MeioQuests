-- Quest pins on the world map: where each quest in the log goes next (Data.lua's groups from
-- QuestieDB). Our own data provider and pin template: nothing of WorldMapFrame's is written,
-- and pins are built only while the map is open.
local _, ns = ...
local D = ns.D
local P = {}
ns.P = P

local TEMPLATE = "MeioQuestsMapPinTemplate"
-- cells (row, column) of the classic minimap icon grid, 8x8: Forever lacks the modern atlas file
local ICON_FILE = "Interface\\Minimap\\ObjectIcons"
local ICONS = { slay = { 5, 6 }, loot = { 2, 1 }, object = { 5, 2 }, event = { 3, 5 },
  turnin = { 1, 2 }, available = { 1, 1 } }
-- grey: a quest to pick up that's too low to be worth it; file: a whole texture (town folk)
local function SetIcon(texture, kind, grey, file)
  texture:SetDesaturated(grey and true or false)
  if file then
    texture:SetTexture(file)
    texture:SetTexCoord(0, 1, 0, 1)
    return
  end
  local cell = ICONS[kind]
  texture:SetTexture(ICON_FILE)
  texture:SetTexCoord(cell[2] / 8, (cell[2] + 1) / 8, cell[1] / 8, (cell[1] + 1) / 8)
end
P.SetIcon = SetIcon

-- a white disc, tinted per quest
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
-- where a quest sends you; ? turn-in, ! available and town folk keep their icons (as pfquest)
local OBJECTIVE = { slay = true, loot = true, object = true, event = true }
P.OBJECTIVE = OBJECTIVE

-- one hue per quest, the same every session: Knuth's multiplicative hash spreads neighbouring
-- IDs round the wheel (the product stays below 2^53, exact in a double). HSV s 0.65, v 1.
function P.Colour(questID)
  local h = (questID * 2654435761) % 4294967296 / 4294967296 * 6
  local i = math.floor(h)
  local f, s = h - i, 0.65
  local p, q, t = 1 - s, 1 - s * f, 1 - s * (1 - f)
  if i == 0 then return 1, t, p end
  if i == 1 then return q, 1, p end
  if i == 2 then return p, 1, t end
  if i == 3 then return p, q, 1 end
  if i == 4 then return t, p, 1 end
  return 1, p, q
end

local function Shape(texture, size, r, g, b)
  texture:SetTexture(DISC)
  texture:SetSize(size, size)
  texture:SetVertexColor(r, g, b)
  texture:Show()
end

-- f: a pin frame with Icon, Border and Disc; d: its data; size: the frame's
function P.Paint(f, d, size)
  SetIcon(f.Icon, d.kind, d.grey, d.icon)
  local objective = OBJECTIVE[d.kind] and ns.db
  local colours = objective and ns.db.questColours
  local dots = objective and ns.db.pinStyle == "dots"
  local r, g, b = 1, 0.82, 0
  if colours then r, g, b = P.Colour(d.questID) end
  f.Icon:SetShown(not dots)
  if dots then
    Shape(f.Border, size * 0.8, 0, 0, 0)
    Shape(f.Disc, size * 0.62, r, g, b)
  else
    f.Border:Hide()
    if colours then Shape(f.Disc, size * 1.2, r, g, b) else f.Disc:Hide() end
  end
end

local MUTED = "|cff999999"
-- spots closer than this (share of the map's width) make one pin; the art is 3:2
local MERGE = { zone = 0.025, continent = 0.008 }
local SIZE = { zone = 16, continent = 10 }

local function On() return ns.db and ns.db.mapPins end

function P.LogQuests()
  local out = {}
  for i = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(i)
    if info and not info.isHeader and not info.isHidden and (info.questID or 0) > 0 then
      out[#out + 1] = info
    end
  end
  return out
end

local function Scale(mapID)
  local info = mapID and C_Map.GetMapInfo(mapID)
  local t = info and info.mapType
  if t == Enum.UIMapType.Zone then return "zone" end
  if t == Enum.UIMapType.Continent then return "continent" end
end

-- Merged spots of the log's quests, with available of quests to pick up, and of town (town
-- folk groups). pos(areaID, x, y) -> a, b, place (nil: not shown); spots closer than close
-- (b: close * aspect) in one place make one pin: per quest and kind for the log, per giver
-- spot for quests to pick up, per kind of town folk (the others there go in its .more).
function P.Collect(pos, close, aspect, available, town)
  local out = {}
  -- placed spots by grid cell of close x close * aspect: a merge looks at 9 cells only
  local function Near(placed, place, a, b)
    local cells = placed[place or 0]
    if not cells then return nil end
    local cx, cy = math.floor(a / close), math.floor(b / (close * aspect))
    for i = cx - 1, cx + 1 do
      local column = cells[i]
      for j = cy - 1, cy + 1 do
        for _, p in ipairs(column and column[j] or {}) do
          if math.abs(p.a - a) < close and math.abs(p.b - b) < close * aspect then return p end
        end
      end
    end
  end
  local function Keep(placed, p)
    local key = p.place or 0
    local cx, cy = math.floor(p.a / close), math.floor(p.b / (close * aspect))
    placed[key] = placed[key] or {}
    placed[key][cx] = placed[key][cx] or {}
    placed[key][cx][cy] = placed[key][cx][cy] or {}
    table.insert(placed[key][cx][cy], p)
  end
  local function Place(placed, q, g)
    D.EachSpot(g.spawns, function(areaID, x, y)
      local a, b, place = pos(areaID, x, y)
      if not a then return end
      local p = Near(placed, place, a, b)
      local shared = g.kind == "available" or g.kind == "town"
      if p then
        if shared and (p.questID ~= q.questID or p.npcID ~= g.npcID) then
          p.more = p.more or {}
          for _, m in ipairs(p.more) do
            if m.questID == q.questID and m.npcID == g.npcID then return end
          end
          p.more[#p.more + 1] = { questID = q.questID, title = q.title, level = q.level,
            kind = g.kind, name = g.name, npcID = g.npcID, sub = g.sub, label = g.label }
          p.grey = p.grey and g.trivial
        end
        return
      end
      p = { questID = q.questID, title = q.title, level = q.level, kind = g.kind,
        name = g.name, line = g.line, grey = g.trivial, a = a, b = b, place = place,
        npcID = g.npcID, sub = g.sub, label = g.label, town = g.town, icon = g.icon }
      Keep(placed, p)
      out[#out + 1] = p
    end)
  end
  local log = P.LogQuests()
  local focus = ns.db.focusedOnly and C_SuperTrack.GetSuperTrackedQuestID() or 0
  for _, q in ipairs(log) do
    if q.questID == focus then
      log = { q }
      break
    end
  end
  for _, q in ipairs(log) do
    -- one pin per kind of spot in each place: a quest's drops from five mobs make one bag
    local placedByKind = {}
    for _, g in ipairs(D.Groups(q.questID)) do
      placedByKind[g.kind] = placedByKind[g.kind] or {}
      Place(placedByKind[g.kind], q, g)
    end
  end
  if available then
    local placed = {}
    for _, g in ipairs(ns.A.Groups()) do Place(placed, g, g) end
  end
  if town then
    local placedByTown = {}
    for _, g in ipairs(town) do
      placedByTown[g.town] = placedByTown[g.town] or {}
      Place(placedByTown[g.town], g, g)
    end
  end
  return out
end

local SCALE = { turnin = 1.5, available = 1.25, town = 1.15 }
-- drawn last, on top; town folk under every quest pin
local LAYER = { town = -1, available = 1, turnin = 2 }
P.SCALE, P.LAYER = SCALE, LAYER

-- { questID, title, level, kind, name, line, grey, more, x, y, size } per pin on a map
function P.Build(mapID)
  local scale = Scale(mapID)
  if not (scale and D.Available()) then return {} end
  local merge = MERGE[scale]
  local town
  if scale == "zone" then
    -- Blizzard's own flight points, where its map draws them
    local blizzardTaxi = C_TaxiMap and C_TaxiMap.ShouldMapShowTaxiNodes
      and C_TaxiMap.ShouldMapShowTaxiNodes(mapID)
    town = ns.TF.Groups(blizzardTaxi and { flight = true } or nil)
  end
  local out = P.Collect(function(areaID, x, y) return D.MapPos(mapID, areaID, x, y) end,
    merge, 1.5, scale == "zone" and ns.db.availablePins, town)
  for _, p in ipairs(out) do
    p.x, p.y = p.a, p.b
    p.size = SIZE[scale] * (SCALE[p.kind] or 1)
  end
  table.sort(out, function(a, b)
    local la, lb = LAYER[a.kind] or 0, LAYER[b.kind] or 0
    if la ~= lb then return la < lb end
    return a.y < b.y
  end)
  return out
end

local function Error(msg)
  if UIErrorsFrame then UIErrorsFrame:AddMessage(msg, 1, 0.82, 0) end
end

-- Forever's own waypoint (the map pin and arrow)
function P.Waypoint(mapID, d)
  if not (C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(mapID)) then
    Error("No waypoint can go on this map.")
    return
  end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, d.x, d.y))
  if C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  ns.Print("waypoint set on " .. d.name)
end

--------------------------------------------------
-- Pins
--------------------------------------------------
local Pin = {}

function Pin:OnLoad()
  self:SetScalingLimits(1, 1.0, 1.2)
end

function Pin:OnAcquired(d)
  self.data = d
  -- town folk under every quest pin, above MeioMap's dungeon entrances
  self:UseFrameLevelType(d.kind == "town" and "PIN_FRAME_LEVEL_FLIGHT_POINT"
    or "PIN_FRAME_LEVEL_ACTIVE_QUEST")
  self:SetSize(d.size, d.size)
  P.Paint(self, d, d.size)
  self:SetPosition(d.x, d.y)
end

function Pin:OnReleased()
  self.data = nil
end

-- the map sets right-click passthrough on every pin it acquires, which is protected in a
-- fight: ours take the right-click themselves and zoom out
function Pin:SetPassThroughButtons() end

local function QuestTitle(d)
  local c = GetQuestDifficultyColor(d.level or 0)
  local level = (d.level or 0) > 0 and ("[" .. d.level .. "] ") or ""
  return level .. (d.title or "?"), c.r, c.g, c.b
end

local function AddSpot(d, seen)
  local nf = NORMAL_FONT_COLOR
  if d.kind == "turnin" then
    local text = "Turn in: |cffffffff" .. d.name .. "|r"
    if not seen[text] then
      seen[text] = true
      GameTooltip:AddLine(text, nf.r, nf.g, nf.b)
    end
    return
  end
  local left = d.line and d.line.text or d.name
  local right = (d.kind == "loot" or not d.line) and d.name ~= left and d.name or ""
  local key = left .. "\t" .. right
  if seen[key] then return end
  seen[key] = true
  GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 0.6, 0.6, 0.6)
end

local CLICKS = { "Click: open in the quest log", "Shift-click: waypoint here",
  "Ctrl-click: focus the quest", "Right-click: zoom out" }
-- a giver with many quests: the tooltip lists this many
local PICKUP_LINES = 10
local CLICKS_AVAILABLE = { "Shift-click: waypoint here", "Right-click: zoom out" }

-- pins' data (the hovered one's first) grouped by quest; clicks: lines shown on Shift
function P.Tooltip(owner, anchor, list, clicks)
  local order, byQuest, pickUp, seenPickUp, town, seenTown = {}, {}, {}, {}, {}, {}
  local function Add(d)
    if d.kind == "town" then
      if not seenTown[d.npcID] then
        seenTown[d.npcID] = true
        town[#town + 1] = d
      end
      return
    end
    if d.kind == "available" then
      if not seenPickUp[d.questID] then
        seenPickUp[d.questID] = true
        pickUp[#pickUp + 1] = d
      end
      return
    end
    if not byQuest[d.questID] then
      byQuest[d.questID] = {}
      order[#order + 1] = d.questID
    end
    table.insert(byQuest[d.questID], d)
  end
  for _, d in ipairs(list) do
    Add(d)
    for _, m in ipairs(d.more or {}) do Add(m) end
  end
  GameTooltip:SetOwner(owner, anchor)
  local first = true
  local function Line(text, r, g, b)
    if first then GameTooltip:SetText(text, r, g, b) else GameTooltip:AddLine(text, r, g, b) end
    first = false
  end
  for _, id in ipairs(order) do
    local group = byQuest[id]
    if not first then GameTooltip:AddLine(" ") end
    Line(QuestTitle(group[1]))
    local seen = {}
    for _, d in ipairs(group) do AddSpot(d, seen) end
  end
  if #pickUp > 0 then
    if not first then GameTooltip:AddLine(" ") end
    local nf = NORMAL_FONT_COLOR
    Line("Quests to pick up", nf.r, nf.g, nf.b)
    for i, d in ipairs(pickUp) do
      if i > PICKUP_LINES then
        GameTooltip:AddLine(MUTED .. "and " .. (#pickUp - PICKUP_LINES) .. " more|r")
        break
      end
      local text, r, g, b = QuestTitle(d)
      GameTooltip:AddDoubleLine(text, d.name, r, g, b, 0.6, 0.6, 0.6)
    end
  end
  for i, d in ipairs(town) do
    if i > PICKUP_LINES then
      GameTooltip:AddLine(MUTED .. "and " .. (#town - PICKUP_LINES) .. " more|r")
      break
    end
    if first then
      GameTooltip:SetText(d.name, 1, 1, 1)
      GameTooltip:AddLine(d.sub or d.label, 0.6, 0.6, 0.6)
      first = false
    else
      if i == 1 then GameTooltip:AddLine(" ") end
      GameTooltip:AddDoubleLine(d.name, d.sub or d.label, 1, 1, 1, 0.6, 0.6, 0.6)
    end
  end
  if clicks and IsShiftKeyDown() then
    GameTooltip:AddLine(" ")
    for _, line in ipairs(clicks) do GameTooltip:AddLine(MUTED .. line .. "|r") end
  elseif clicks and not GameTooltip.meioShiftHint then
    GameTooltip:AddLine(MUTED .. "Shift: more|r")
    GameTooltip.meioShiftHint = true
  end
  GameTooltip:Show()
end

-- pins near the cursor: frames whose centre is within reach of this one's
function P.Near(self, frames)
  local cx, cy = self:GetCenter()
  local reach = self:GetWidth() * 0.6
  local list = { self.data }
  for _, pin in ipairs(frames) do
    local x, y = pin:GetCenter()
    if pin ~= self and pin.data and x and cx and math.abs(x - cx) <= reach
      and math.abs(y - cy) <= reach then
      list[#list + 1] = pin.data
    end
  end
  return list
end

function Pin:OnMouseEnter()
  local frames = {}
  for pin in self:GetMap():EnumeratePinsByTemplate(TEMPLATE) do frames[#frames + 1] = pin end
  P.Tooltip(self, "ANCHOR_RIGHT", P.Near(self, frames),
    (self.data.kind == "available" or self.data.kind == "town") and CLICKS_AVAILABLE or CLICKS)
end

function Pin:OnMouseLeave()
  GameTooltip_Hide()
end

function Pin:OnClick(button)
  local d, map = self.data, self:GetMap()
  if not d then return end
  if button == "RightButton" then
    map:NavigateToParentMap()
  elseif IsShiftKeyDown() then
    P.Waypoint(map:GetMapID(), d)
  elseif d.kind == "available" or d.kind == "town" then
    return
  elseif IsControlKeyDown() then
    ns.Q.ToggleFocus(d.questID)
  elseif InCombatLockdown() then
    Error("The quest log can't be opened from the map in a fight.")
  elseif QuestMapFrame_OpenToQuestDetails then
    QuestMapFrame_OpenToQuestDetails(d.questID)
  end
end

--------------------------------------------------
-- Data provider
--------------------------------------------------
local provider

function P.Start()
  if provider or not (WorldMapFrame and MapCanvasDataProviderMixin and MapCanvasPinMixin) then
    return
  end
  MeioQuestsMapPinMixin = CreateFromMixins(MapCanvasPinMixin, Pin)
  GameTooltip:HookScript("OnTooltipCleared", function(tip) tip.meioShiftHint = nil end)
  provider = CreateFromMixins(MapCanvasDataProviderMixin)
  function provider:RemoveAllData()
    self:GetMap():RemoveAllPinsByTemplate(TEMPLATE)
  end
  function provider:RefreshAllData()
    self:RemoveAllData()
    if not On() then return end
    local map = self:GetMap()
    local ok, pins = pcall(P.Build, map:GetMapID())
    if not ok then return geterrorhandler()(pins) end
    for _, d in ipairs(pins) do map:AcquirePin(TEMPLATE, d) end
  end
  WorldMapFrame:AddDataProvider(provider)
  P.provider = provider
end

-- the quest log changed or the toggle flipped: only an open map redraws now
function P.Refresh()
  if provider and provider:GetMap() and WorldMapFrame:IsShown() then provider:RefreshAllData() end
end
