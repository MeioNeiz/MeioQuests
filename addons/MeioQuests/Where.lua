-- "Where to go" in the world map's quest details, between the objectives and the description:
-- per unfinished objective the mobs, objects and vendors it comes from (QuestieDB through
-- Data.lua), each at its nearest spot with zone, coords and yards. Click: a waypoint (MeioMap's
-- arrow when it's loaded) and that zone on the map; Wowhead links to copy.
-- Nothing of Blizzard's is written but QuestInfoDescriptionHeader's anchor, which
-- QuestInfo_Display sets afresh on every call.
local _, ns = ...
local D = ns.D
local W = {}
ns.W = W

local WIDTH = 285
local ROW_H = 28
local MAX_PER_LINE = 3
local GAP = -20 -- Blizzard's gap above the Description header
local WOWHEAD = "https://www.wowhead.com/forever/%s=%d"
local MUTED = "|cff999999"
local VERB = { slay = "Kill", drop = "Drops from", vendor = "Buy from", container = "Loot",
  object = "Use", turnin = "Turn in to" }
local ICON_KIND = { drop = "loot", vendor = "loot", container = "loot" }

local frame, details
local rows, labels = {}, {}

--------------------------------------------------
-- Wowhead links in a box to copy
--------------------------------------------------
local function CopyHook(box)
  if box.meioQuestsHooked then return end
  box.meioQuestsHooked = true
  box:HookScript("OnKeyDown", function(b, key)
    if not (b.meioQuestsURL and key == "C" and IsControlKeyDown()) then return end
    ns.Print("copied to clipboard: " .. b.meioQuestsURL)
    b.meioQuestsURL = nil
    C_Timer.After(0, function() b:GetParent():Hide() end)
  end)
  box:HookScript("OnHide", function(b) b.meioQuestsURL = nil end)
end

StaticPopupDialogs.MEIOQUESTS_WOWHEAD = {
  text = "%s\nCtrl+C to copy, then paste in your browser",
  button1 = CLOSE,
  hasEditBox = true,
  editBoxWidth = 320,
  OnShow = function(dialog, url)
    local box = dialog.GetEditBox and dialog:GetEditBox() or dialog.editBox
    box:SetText(url)
    box:HighlightText()
    box:SetFocus()
    CopyHook(box)
    box.meioQuestsURL = url
  end,
  EditBoxOnTextChanged = function(box, url)
    if box:GetText() ~= url then
      box:SetText(url)
      box:HighlightText()
    end
  end,
  EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
  EditBoxOnEnterPressed = function(box) box:GetParent():Hide() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

function W.Wowhead(kind, id, name)
  if not (kind and id) then return end
  StaticPopup_Show("MEIOQUESTS_WOWHEAD", name or (kind .. " " .. id), nil, WOWHEAD:format(kind, id))
end

--------------------------------------------------
-- Where each source is
--------------------------------------------------
local function Continent(mapID)
  for _ = 1, 5 do
    local info = mapID and C_Map.GetMapInfo(mapID)
    if not info then return nil end
    if info.mapType == Enum.UIMapType.Continent then return info.name end
    mapID = info.parentMapID
  end
end

-- the source's nearest spot: { areaID, x, y, dist, far, count }; far: another continent's
-- name. Without a position, a spot in the player's zone, else the first.
local function Nearest(g, px, py, pi, here)
  local best, count = nil, 0
  D.EachSpot(g.spawns, function(areaID, x, y)
    count = count + 1
    local wx, wy, wi = D.SpotWorld(areaID, x, y)
    local dist
    if wx and px then
      dist = math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2)
      if wi ~= pi then dist = D.OTHER_PLACE + dist end
    end
    local better
    if not best then
      better = true
    elseif dist and best.dist then
      better = dist < best.dist
    elseif dist then
      better = true
    elseif not best.dist then
      better = best.areaID ~= here and areaID == here
    end
    if better then best = { areaID = areaID, x = x, y = y, dist = dist } end
  end)
  if not best then return nil end
  best.count = count
  if best.dist and best.dist >= D.OTHER_PLACE then best.far = Continent(D.UiMapOf(best.areaID)) end
  return best
end

-- { { line, sources = { { g, spot }, ... }, more }, ... } in the log's order, a turn-in last
local function Buckets(questID)
  local px, py, pi = D.PlayerWorld()
  local here = D.PlayerAreaID()
  local out, byLine = {}, {}
  for _, g in ipairs(D.Groups(questID)) do
    local key = g.line or g.kind
    local b = byLine[key]
    if not b then
      b = { line = g.line, sources = {}, seen = {} }
      byLine[key] = b
      out[#out + 1] = b
    end
    local spot = Nearest(g, px, py, pi, here)
    -- QuestieDB lists look-alike NPCs under one name: keep the nearest
    local same = g.how .. ":" .. g.name
    local had = b.seen[same]
    if spot then
      if not had then
        b.sources[#b.sources + 1] = { g = g, spot = spot, order = #b.sources }
        b.seen[same] = b.sources[#b.sources]
      elseif spot.dist and (not had.spot.dist or spot.dist < had.spot.dist) then
        spot.count = spot.count + had.spot.count
        had.g, had.spot = g, spot
      else
        had.spot.count = had.spot.count + spot.count
      end
    end
  end
  for _, b in ipairs(out) do
    table.sort(b.sources, function(a, c)
      local da, dc = a.spot.dist, c.spot.dist
      if da and dc and da ~= dc then return da < dc end
      if (da == nil) ~= (dc == nil) then return da ~= nil end
      return a.order < c.order
    end)
    b.more = math.max(0, #b.sources - MAX_PER_LINE)
  end
  return out
end
W.Buckets = Buckets

local function SourceText(g)
  local verb = VERB[g.how]
  return verb and (verb .. " " .. g.name) or g.name
end

local function PlaceText(spot)
  local zone = D.ZoneName(spot.areaID) or "?"
  return ("%s %.1f, %.1f"):format(zone, spot.x, spot.y)
end

local function Distance(spot)
  return spot.far or D.Yards(spot.dist) or ""
end

--------------------------------------------------
-- Clicks
--------------------------------------------------
function W.Go(g, spot)
  local mapID = D.UiMapOf(spot.areaID)
  if not mapID then return false end
  local x, y = spot.x / 100, spot.y / 100
  local api = rawget(_G, "MeioMapAPI")
  local ok = false
  if api and api.SetWaypoint then
    ok = api.SetWaypoint(mapID, x, y, g.name)
  elseif C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(mapID) then
    ok = C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, x, y)) ~= false
    if ok and C_SuperTrack.SetSuperTrackedUserWaypoint then
      C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end
  end
  if ok then
    ns.Print("waypoint set on " .. g.name .. " (" .. PlaceText(spot) .. ")")
  else
    ns.Print("no waypoint can go on that map")
  end
  -- Blizzard closes the quest details when the map leaves the quest's zone. Changing the map
  -- from addon code in a fight is where map taint bites: not then
  local map = WorldMapFrame
  if map and map:IsShown() and not InCombatLockdown() and map:GetMapID() ~= mapID then
    map:SetMapID(mapID)
  end
  return ok
end

local function RowEnter(row)
  local g, spot = row.g, row.spot
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(g.name, 1, 1, 1)
  local where = PlaceText(spot)
  local dist = Distance(spot)
  GameTooltip:AddDoubleLine(where, dist, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g,
    NORMAL_FONT_COLOR.b, 1, 1, 1)
  if spot.count > 1 then
    GameTooltip:AddLine("Nearest of " .. spot.count .. " spots", 1, 1, 1)
  end
  GameTooltip:AddLine(MUTED .. "Click: waypoint here and show it on the map|r")
  if g.idType then GameTooltip:AddLine(MUTED .. "Right-click: Wowhead link|r") end
  GameTooltip:Show()
end

local function RowClick(row, button)
  if button == "RightButton" then
    W.Wowhead(row.g.idType, row.g.id, row.g.name)
  else
    W.Go(row.g, row.spot)
  end
end

--------------------------------------------------
-- The block
--------------------------------------------------
local function Row(i)
  local row = rows[i]
  if row then return row end
  row = CreateFrame("Button", nil, frame)
  row:SetSize(WIDTH, ROW_H)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.12)
  row.Icon = row:CreateTexture(nil, "ARTWORK")
  row.Icon:SetSize(14, 14)
  row.Icon:SetPoint("TOPLEFT", 2, -2)
  row.Text = row:CreateFontString(nil, "ARTWORK", "QuestFontNormalSmall")
  row.Text:SetPoint("TOPLEFT", 20, -2)
  row.Text:SetWidth(WIDTH - 90)
  row.Text:SetJustifyH("LEFT")
  row.Text:SetWordWrap(false)
  row.Right = row:CreateFontString(nil, "ARTWORK", "QuestFontNormalSmall")
  row.Right:SetPoint("TOPRIGHT", -4, -2)
  row.Right:SetWidth(68)
  row.Right:SetJustifyH("RIGHT")
  row.Right:SetWordWrap(false)
  row.Sub = row:CreateFontString(nil, "ARTWORK", "QuestFontNormalSmall")
  row.Sub:SetPoint("TOPLEFT", row.Text, "BOTTOMLEFT", 0, -1)
  row.Sub:SetWidth(WIDTH - 24)
  row.Sub:SetJustifyH("LEFT")
  row.Sub:SetWordWrap(false)
  row:SetScript("OnEnter", RowEnter)
  row:SetScript("OnLeave", GameTooltip_Hide)
  row:SetScript("OnClick", RowClick)
  rows[i] = row
  return row
end

local function Label(i)
  local fs = labels[i]
  if fs then return fs end
  fs = frame:CreateFontString(nil, "ARTWORK", "QuestFontNormalSmall")
  fs:SetWidth(WIDTH)
  fs:SetJustifyH("LEFT")
  labels[i] = fs
  return fs
end

local function Make(parent)
  frame = CreateFrame("Frame", nil, parent)
  frame:SetWidth(WIDTH)
  frame:SetHeight(1)
  frame.Header = frame:CreateFontString(nil, "ARTWORK", "QuestTitleFont")
  frame.Header:SetPoint("TOPLEFT")
  frame.Header:SetText("Where to go")
  local wh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  wh:SetSize(74, 20)
  wh:SetPoint("RIGHT", frame, "TOPRIGHT", -4, -9)
  wh:SetText("Wowhead")
  wh:SetScript("OnClick", function()
    local id = details and details.questID
    if id then W.Wowhead("quest", id, C_QuestLog.GetTitleForQuestID(id)) end
  end)
  wh:SetScript("OnEnter", function(b)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:SetText("Wowhead")
    GameTooltip:AddLine("This quest's Wowhead page, in a box to copy", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  wh:SetScript("OnLeave", GameTooltip_Hide)
  frame.Wowhead = wh
  frame.Empty = frame:CreateFontString(nil, "ARTWORK", "QuestFontNormalSmall")
  frame.Empty:SetWidth(WIDTH)
  frame.Empty:SetJustifyH("LEFT")
  -- yards follow the player while the details show
  local wait = 1
  frame:SetScript("OnUpdate", function(_, elapsed)
    wait = wait - elapsed
    if wait > 0 then return end
    wait = 1
    W.Refresh()
  end)
end

local function Tint(text, header)
  -- Blizzard colours its own text for the parchment or for light text: take its colours
  local r, g, b = QuestInfoObjectivesText:GetTextColor()
  local hr, hg, hb = QuestInfoDescriptionHeader:GetTextColor()
  frame.Header:SetTextColor(hr, hg, hb)
  for _, fs in ipairs(text) do fs:SetTextColor(r, g, b) end
  for _, fs in ipairs(header) do fs:SetTextColor(r, g, b, 0.75) end
end

-- lays the block out for the quest; its height
local function Layout(questID)
  local y = -24
  local nRow, nLabel = 0, 0
  local text, soft = {}, {}
  local buckets = Buckets(questID)
  local anything = false
  for _, b in ipairs(buckets) do
    if #b.sources > 0 then
      anything = true
      if b.line and type(b.line.text) == "string" then
        nLabel = nLabel + 1
        local fs = Label(nLabel)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 0, y)
        fs:SetText(b.line.text)
        fs:Show()
        text[#text + 1] = fs
        y = y - fs:GetStringHeight() - 2
      end
      for i = 1, math.min(#b.sources, MAX_PER_LINE) do
        local s = b.sources[i]
        nRow = nRow + 1
        local row = Row(nRow)
        row.g, row.spot = s.g, s.spot
        ns.P.SetIcon(row.Icon, ICON_KIND[s.g.how] or s.g.kind)
        row.Text:SetText(SourceText(s.g))
        row.Right:SetText(Distance(s.spot))
        row.Sub:SetText(PlaceText(s.spot))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, y)
        row:Show()
        text[#text + 1] = row.Text
        text[#text + 1] = row.Right
        soft[#soft + 1] = row.Sub
        y = y - ROW_H
      end
      if b.more > 0 then
        nLabel = nLabel + 1
        local fs = Label(nLabel)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 20, y)
        fs:SetText(("and %d more"):format(b.more))
        fs:Show()
        soft[#soft + 1] = fs
        y = y - fs:GetStringHeight() - 2
      end
      y = y - 4
    end
  end
  for i = nRow + 1, #rows do rows[i]:Hide() end
  for i = nLabel + 1, #labels do labels[i]:Hide() end
  frame.Empty:SetShown(not anything)
  if not anything then
    frame.Empty:ClearAllPoints()
    frame.Empty:SetPoint("TOPLEFT", 0, y)
    frame.Empty:SetText(D.Available() and "Not in Questie's data yet: try Wowhead."
      or "Places need QuestieDB (comes with Questie): try Wowhead.")
    soft[#soft + 1] = frame.Empty
    y = y - frame.Empty:GetStringHeight()
  end
  Tint(text, soft)
  return -y
end

local function On() return ns.db and ns.db.whereToGo end

---@type { rel: ScriptRegion, x: number, y: number }?
local saved -- Blizzard's anchor of the Description header
local function Restore()
  if frame then frame:Hide() end
  local header = QuestInfoDescriptionHeader
  local _, rel = header:GetPoint(1)
  if frame and rel == frame and saved then
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", saved.rel, "BOTTOMLEFT", saved.x, saved.y)
  end
end

-- after QuestInfo_Display has laid out the details (before Blizzard shows them): ours goes in
-- above the Description
local function Place()
  local parent = details.ScrollFrame.Contents
  local questID = details.questID
  if not (On() and questID) then
    Restore()
    return
  end
  if not frame then Make(parent) end
  local header = QuestInfoDescriptionHeader
  local _, rel, _, x, y = header:GetPoint(1)
  if not rel then return end
  ---@cast x number?
  ---@cast y number?
  if rel ~= frame then saved = { rel = rel, x = x or 0, y = y or 0 } end
  if not saved then return end
  local height = Layout(questID)
  local changed = math.abs(frame:GetHeight() - height) > 0.5
  frame:SetHeight(height)
  frame:SetParent(parent)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", saved.rel, "BOTTOMLEFT", saved.x, saved.y)
  frame:Show()
  if rel ~= frame then
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, GAP)
  end
  if changed or rel ~= frame then details.ScrollFrame:UpdateScrollChildRect() end
end

function W.Refresh()
  if not details then return end
  local ok, err = pcall(Place)
  if not ok then geterrorhandler()(err) end
end

-- the frame and its rows, for the scenario
function W.Frame() return frame, rows end

local function Hook()
  if details or not (QuestMapFrame and QuestMapFrame.DetailsFrame and QuestInfo_Display) then
    return details ~= nil
  end
  details = QuestMapFrame.DetailsFrame
  hooksecurefunc("QuestInfo_Display", function(template, parent)
    if template == QUEST_TEMPLATE_MAP_DETAILS and parent == details.ScrollFrame.Contents then
      W.Refresh()
    end
  end)
  return true
end

function W.Start()
  if Hook() then return end
  local f = CreateFrame("Frame")
  f:RegisterEvent("ADDON_LOADED")
  f:SetScript("OnEvent", function(self)
    if Hook() then self:UnregisterAllEvents() end
  end)
end
