-- Quest tracker: watched quests (or all) by zone, distance, level or progress, in our own
-- window. Parking Blizzard's tracker and opening a quest through a secure click on its header
-- are adapted from FlareUI's tracker (MIT, Copyright (c) FlareUI authors), which found that
-- opening the map or quest details from addon code taints the map's quest pins on Forever.
-- Lines are plain buttons and move freely; the one secure button (the click-through) is
-- placed by screen position, shown only out of combat and hidden as a fight starts.
local _, ns = ...

local WIDTH, HEADER, PAD, INDENT = 250, 20, 6, 10
local TITLE_H, OBJ_H, ZONE_H, GAP = 15, 13, 16, 3
local MAX_HEIGHT = 420
local MIN_W, MAX_W, MIN_H, MAX_H = 180, 480, 80, 1000
local GOLD, MUTED, GOOD, BAD = "|cffffd100", "|cff999999", "|cff80ff80", "|cffff8080"
local WARN = "|cffff9933"
-- Forever numbers its own quests from 60000: of the ~1,230 quests Questie has traced on
-- Forever but Classic never had, all but 15 are
local FOREVER_FIRST_ID = 60000
local FOREVER_STAR = " |A:PetJournal-FavoritesIcon:%d:%d|a"
local SORTS = { "zone", "distance", "level", "progress" }
local SORT_NAMES = { zone = "Zone", distance = "Distance", level = "Level", progress = "Progress" }

local Q = { sorts = SORTS, sortNames = SORT_NAMES }
ns.Q = Q
local issecret = issecretvalue or function() return false end

local function DB() return ns.db.tracker end
local function Char() return ns.char end
-- size from the grip: width, and the height past which the list scrolls
local function Width() return DB().size and DB().size[1] or WIDTH end
local function MaxHeight() return DB().size and DB().size[2] or MAX_HEIGHT end

-- search: lowercased words, all must match; not saved (a /reload clears it)
local search = { text = nil, words = nil }
Q.search = search

--------------------------------------------------
-- Reading the log
--------------------------------------------------
local function Watched(id) return C_QuestLog.GetQuestWatchType(id) ~= nil end

-- quest timers as FlareUI reads them: seconds left by quest, and the full time (the client's,
-- else the most this session has seen) for the colour
local timers, timerTotals = {}, {}
local TIMER_COLOURS = { "|cffff4040", "|cffff8026", "|cffffff00", "|cff40ff40" }
local function ReadTimers()
  wipe(timers)
  local list = C_QuestLog.GetQuestTimers and C_QuestLog.GetQuestTimers()
  for _, t in ipairs(type(list) == "table" and list or {}) do
    local id, seconds = t.questID, t.questTimer
    if type(id) == "number" and type(seconds) == "number" and not issecret(seconds) then
      timers[id] = seconds
      local total = timerTotals[id] or C_QuestLog.GetTimeAllowed and C_QuestLog.GetTimeAllowed(id)
      timerTotals[id] = math.max(type(total) == "number" and total or 0, seconds)
    end
  end
end

-- "Time left: 4:32", red in its last quarter, orange, yellow, green in its first
local function TimerText(id, seconds)
  seconds = math.max(0, math.floor(seconds))
  local total = timerTotals[id]
  local quarter = total and total > 0 and math.floor(seconds / total * 4) + 1 or 4
  local colour = TIMER_COLOURS[math.max(1, math.min(4, quarter))]
  if seconds <= 1 then return colour .. "Time's up!|r" end
  local h, m, sec = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
  local clock = h > 0 and ("%d:%02d:%02d"):format(h, m, sec) or ("%d:%02d"):format(m, sec)
  return colour .. "Time left: " .. clock .. "|r"
end

local function Progress(id, objectives)
  if C_QuestLog.IsComplete(id) then return 1 end
  local sum = 0
  for _, o in ipairs(objectives) do
    local need = type(o.numRequired) == "number" and o.numRequired or 0
    local have = type(o.numFulfilled) == "number" and o.numFulfilled or 0
    sum = sum + (o.finished and 1 or need > 0 and math.min(have / need, 1) or 0)
  end
  return #objectives > 0 and sum / #objectives or 0
end

-- yards to where the quest goes next, and that spot: QuestieDB's first (Blizzard's own
-- distance answers for few quests on Forever), else Blizzard's; math.huge when neither knows
function Q.Where(id)
  local best = ns.D.Nearest(id)
  if best and best.dist then return best.dist, best end
  local d = C_QuestLog.GetDistanceSqToQuest and C_QuestLog.GetDistanceSqToQuest(id)
  if type(d) ~= "number" or issecret(d) then return math.huge, best end
  return math.sqrt(d), best
end

local function Tag(id, info)
  local tag = C_QuestLog.GetQuestTagInfo and C_QuestLog.GetQuestTagInfo(id)
  local name = type(tag) == "table" and tag.tagName
  if name and name ~= "" then return name end
  if (info.suggestedGroup or 0) > 1 then return "Group " .. info.suggestedGroup end
end

function Q.Forever(id) return type(id) == "number" and id >= FOREVER_FIRST_ID end

-- "Return to Lord Ello Ebonlocke", with the zone when it isn't this one
local function ReturnTo(q)
  local n = q.nearest
  if not (q.complete and n) then return nil end
  local zone = n.zone ~= ns.D.PlayerAreaID() and ns.D.ZoneName(n.zone)
  return "Return to " .. n.name .. (zone and (" (" .. zone .. ")") or "")
end

-- name, zone, objectives and who to return to
local function Matches(q)
  local parts = { q.title, q.zone, ReturnTo(q) or "" }
  for _, o in ipairs(q.objectives) do
    if type(o.text) == "string" and not issecret(o.text) then parts[#parts + 1] = o.text end
  end
  local hay = table.concat(parts, "\n"):lower()
  for _, word in ipairs(search.words) do
    if not hay:find(word, 1, true) then return false end
  end
  return true
end

-- the log in order, every quest with its zone (the log's heading above it). Searching: every
-- quest that matches, watched or not.
function Q.Read()
  local quests, count = {}, 0
  local zone = "Other"
  local db = DB()
  local focus = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID
    and C_SuperTrack.GetSuperTrackedQuestID() or 0
  ReadTimers()
  for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
    local info = C_QuestLog.GetInfo(i)
    if info and info.isHeader then
      zone = info.title or zone
    elseif info and not info.isHidden and info.questID and info.questID > 0 then
      count = count + 1
      local id = info.questID
      local watched = Watched(id)
      -- a running timer shows watched or not
      if watched or db.showUntracked or search.words or timers[id] then
        local objectives = C_QuestLog.GetQuestObjectives(id) or {}
        local distance, nearest = Q.Where(id)
        local q = { id = id, title = info.title or ("Quest " .. id),
          level = info.level or 0, logIndex = i, zone = zone, objectives = objectives,
          complete = C_QuestLog.IsComplete(id), failed = C_QuestLog.IsFailed(id),
          tag = Tag(id, info), untracked = not watched, focused = id == focus,
          progress = Progress(id, objectives), distance = distance, nearest = nearest,
          timer = timers[id] }
        if not search.words or Matches(q) then quests[#quests + 1] = q end
      end
    end
  end
  return quests, count
end

local function CurrentZone()
  return (GetRealZoneText and GetRealZoneText()) or ""
end

-- sort, and (zone order) group under headings, current zone first
function Q.Order(quests, frozen)
  local db = DB()
  local here = CurrentZone()
  local zoneRank, zones = {}, {}
  for _, q in ipairs(quests) do
    if not zoneRank[q.zone] then
      zones[#zones + 1] = q.zone
      zoneRank[q.zone] = q.zone == here and 0 or #zones
    end
  end
  local function key(q)
    if db.sort == "distance" then return q.distance end
    if db.sort == "level" then return q.level end
    if db.sort == "progress" then return -q.progress end
    return 0
  end
  table.sort(quests, function(a, b)
    if frozen then
      local fa, fb = frozen[a.id] or math.huge, frozen[b.id] or math.huge
      if fa ~= fb then return fa < fb end
      return a.logIndex < b.logIndex
    end
    if db.sort == "zone" and a.zone ~= b.zone then return zoneRank[a.zone] < zoneRank[b.zone] end
    if db.focusedFirst and a.focused ~= b.focused then return a.focused end
    if a.untracked ~= b.untracked then return not a.untracked end
    if db.completedLast and a.complete ~= b.complete then return not a.complete end
    local ka, kb = key(a), key(b)
    if ka ~= kb then return ka < kb end
    return a.logIndex < b.logIndex
  end)
  return quests
end

--------------------------------------------------
-- Frame
--------------------------------------------------
local frame = CreateFrame("Frame", "MeioQuestsTracker", UIParent)
frame:SetSize(WIDTH, HEADER)
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:SetFrameStrata("LOW")
frame:Hide()
Q.frame = frame

local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.45)

local header = CreateFrame("Button", nil, frame)
header:SetPoint("TOPLEFT")
header:SetPoint("TOPRIGHT")
header:SetHeight(HEADER)
header:RegisterForDrag("LeftButton")
header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
local band = header:CreateTexture(nil, "BORDER")
band:SetAllPoints()
band:SetColorTexture(0, 0, 0, 0.35)
local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("LEFT", PAD, 0)
local sortText = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
sortText:SetTextColor(0.6, 0.6, 0.6)
local toggle = CreateFrame("Button", nil, header)
toggle:SetSize(16, 16)
toggle:SetPoint("RIGHT", -3, 0)
toggle.icon = toggle:CreateTexture(nil, "ARTWORK")
toggle.icon:SetAllPoints()
toggle:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
sortText:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
Q.header, Q.toggle = header, toggle

-- out of combat only: the item buttons beside it can't move in a fight
header:SetScript("OnDragStart", function()
  if not InCombatLockdown() then frame:StartMoving() end
end)
header:SetScript("OnDragStop", function()
  frame:StopMovingOrSizing()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  DB().point = { point, relPoint, x, y }
  ns.I.Update()
end)

function Q.Place()
  frame:ClearAllPoints()
  local p = DB().point
  if p then
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -300)
  end
  if ns.I then ns.I.Update() end
end

local scroll = CreateFrame("ScrollFrame", nil, frame)
scroll:SetPoint("TOPLEFT", 0, -HEADER)
scroll:SetPoint("BOTTOMRIGHT", 0, 10)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(WIDTH, 1)
scroll:SetScrollChild(content)
scroll:EnableMouseWheel(true)
scroll:SetScript("OnMouseWheel", function(self, delta)
  -- item buttons can't follow the lines in a fight
  if InCombatLockdown() and ns.I.Shown() then return end
  local max = math.max(0, content:GetHeight() - self:GetHeight())
  self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - delta * 30)))
  ns.I.Update()
end)
Q.scroll, Q.content = scroll, content

--------------------------------------------------
-- Lines (pooled; plain buttons, never secure)
--------------------------------------------------
local lines, used = {}, 0
Q.lines = lines
local OnLineClick, OnLineEnter, OnLineLeave

local function GetLine()
  used = used + 1
  local l = lines[used]
  if not l then
    l = CreateFrame("Button", nil, content)
    l:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    l.text = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l.right = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l.right:SetPoint("TOPRIGHT", -PAD, 0)
    l.text:SetJustifyH("LEFT")
    l.text:SetJustifyV("TOP")
    l.hl = l:CreateTexture(nil, "HIGHLIGHT")
    l.hl:SetAllPoints()
    l.hl:SetColorTexture(1, 1, 1, 0.08)
    l:SetScript("OnClick", function(self, button) OnLineClick(self, button) end)
    l:SetScript("OnEnter", function(self) OnLineEnter(self) end)
    l:SetScript("OnLeave", function(self) OnLineLeave(self) end)
    lines[used] = l
  end
  l.questID, l.zone, l.kind = nil, nil, nil
  l:Show()
  return l
end

local function Place(l, y, height, indent, font, text, right)
  l:ClearAllPoints()
  l:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
  l:SetWidth(Width())
  l.text:SetFontObject(font)
  l.right:SetFontObject(font)
  l.right:SetText(right or "")
  l.text:ClearAllPoints()
  l.text:SetPoint("TOPLEFT", PAD + indent, 0)
  local rightW = right and right ~= "" and (l.right:GetStringWidth() + 6) or 0
  l.text:SetWidth(Width() - PAD * 2 - indent - rightW)
  l.text:SetText(text)
  local h = math.max(height, math.ceil(l.text:GetStringHeight() or height))
  l:SetHeight(h)
  return y + h
end

local function Yards(q)
  if q.distance == math.huge then return nil end
  return ns.D.Yards(q.distance)
end

-- the right of a quest's line: Failed, else yards (the nearest quest's white), else Done
local function RightText(q, nearestID)
  if q.failed then return BAD .. "Failed|r" end
  local yards = DB().showDistance and Yards(q)
  if q.complete then return GOOD .. (yards or "Done") .. "|r" end
  if not yards then return nil end
  return (q.id == nearestID and "|cffffffff" or MUTED) .. yards .. "|r"
end

local function ObjectiveText(o)
  local text = o.text
  if type(text) ~= "string" or issecret(text) or text == "" then return nil end
  return text
end

local function Coloured(q)
  local name = q.title
  if DB().showLevel and q.level > 0 then name = "[" .. q.level .. "] " .. name end
  local c = DB().colorNames and GetQuestDifficultyColor and GetQuestDifficultyColor(q.level)
  if c then name = ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name) end
  if DB().foreverStar and Q.Forever(q.id) then
    local size = math.floor(select(2, GameFontNormalSmall:GetFont()) or 12)
    name = name .. FOREVER_STAR:format(size, size)
  end
  if q.tag then name = name .. " " .. MUTED .. "(" .. q.tag .. ")|r" end
  return name
end

--------------------------------------------------
-- Render
--------------------------------------------------
local state = { frozen = nil, last = {} }
Q.state = state
-- the line showing each running timer, for the once-a-second update
local timerLines = {}

function Q.Render()
  local db = DB()
  if not db.enabled then
    frame:Hide()
    ns.I.Update()
    return
  end
  local quests, count = Q.Read()
  Q.Order(quests, state.frozen)
  state.last = quests
  local max = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
  local free = max and max - count
  local countText = max and (free <= 0 and BAD or free <= 2 and WARN or "|cffffffff") .. count
    .. "/" .. max .. "|r" or tostring(count)
  -- one line in chat as the log reaches one free slot (not at login)
  if free == 1 and state.free and state.free > 1 then
    DEFAULT_CHAT_FRAME:AddMessage("|cffb090ffMeioQuests:|r one free slot left in your quest log")
  end
  state.free = free
  title:SetText("Quests " .. countText)
  if Q.PaintSearch then Q.PaintSearch() end
  sortText:SetText(SORT_NAMES[db.sort] or "")
  local char = Char()
  toggle.icon:SetTexture(char.minimized and "Interface\\Buttons\\UI-PlusButton-Up"
    or "Interface\\Buttons\\UI-MinusButton-Up")
  frame:Show()
  used = 0
  wipe(timerLines)
  frame:SetWidth(Width())
  if Q.PlaceGrip then Q.PlaceGrip() end
  if char.minimized then
    for _, l in ipairs(lines) do l:Hide() end
    scroll:Hide()
    frame:SetHeight(HEADER)
    ns.I.Update()
    return
  end
  scroll:Show()

  local nearestID, nearest = nil, ns.D.OTHER_PLACE
  for _, q in ipairs(quests) do
    if not q.complete and q.distance < nearest then nearestID, nearest = q.id, q.distance end
  end
  local y, lastZone = 2, nil
  for _, q in ipairs(quests) do
    local folded = db.sort == "zone" and not search.words and char.collapsedZones[q.zone]
    if db.sort == "zone" and q.zone ~= lastZone then
      lastZone = q.zone
      if y > 2 then y = y + GAP end
      local l = GetLine()
      l.kind, l.zone = "zone", q.zone
      y = Place(l, y, ZONE_H, 0, "GameFontNormalSmall",
        (folded and "+ " or "") .. q.zone)
    end
    if not folded then
      y = y + GAP
      local l = GetLine()
      l.kind, l.questID = "quest", q.id
      y = Place(l, y, TITLE_H, 0, "GameFontNormalSmall", Coloured(q), RightText(q, nearestID))
      -- a timer shows on a folded quest too
      if q.timer then
        local tl = GetLine()
        tl.kind, tl.questID = "objective", q.id
        y = Place(tl, y, OBJ_H, INDENT, "GameFontHighlightSmall", TimerText(q.id, q.timer))
        timerLines[q.id] = tl
      end
      if not char.collapsedQuests[q.id] then
        if q.complete and not q.failed then
          local o = GetLine()
          o.kind, o.questID = "objective", q.id
          y = Place(o, y, OBJ_H, INDENT, "GameFontHighlightSmall",
            GOOD .. (ReturnTo(q) or "Ready to turn in") .. "|r")
        end
        for _, obj in ipairs(q.complete and {} or q.objectives) do
          local text = ObjectiveText(obj)
          if text and not (obj.finished and db.hideFinished) then
            local o = GetLine()
            o.kind, o.questID = "objective", q.id
            y = Place(o, y, OBJ_H, INDENT, "GameFontHighlightSmall",
              obj.finished and (MUTED .. text .. "|r") or ("- " .. text))
          end
        end
      end
    end
  end
  for i = used + 1, #lines do lines[i]:Hide() end
  if #quests == 0 then
    local l = GetLine()
    local empty = search.words and ('No quest in your log matches "%s".'):format(search.text)
      or db.showUntracked and "No quests in your log."
      or "No quests watched. Shift-click one in your quest log."
    y = Place(l, y, OBJ_H, 0, "GameFontDisableSmall", empty)
  end
  content:SetHeight(y + 4)
  content:SetWidth(Width())
  frame:SetWidth(Width())
  -- room at the bottom for the grip
  local height = math.min(HEADER + y + 14, MaxHeight())
  frame:SetHeight(height)
  local maxScroll = math.max(0, content:GetHeight() - scroll:GetHeight())
  if scroll:GetVerticalScroll() > maxScroll then scroll:SetVerticalScroll(maxScroll) end
  ns.I.Update()
end

-- quest events come in bursts: one render per burst
local queued = false
function Q.Request()
  if queued then return end
  queued = true
  C_Timer.After(0.1, function()
    queued = false
    Q.Render()
  end)
end

-- once a second while a timer shows; one that ended (turned in, failed) takes a redraw
function Q.UpdateTimers()
  if not next(timerLines) then return end
  ReadTimers()
  for id, l in pairs(timerLines) do
    if not timers[id] then return Q.Request() end
    l.text:SetText(TimerText(id, timers[id]))
  end
end

-- in a fight quests keep their places (no line jumps away from the mouse); new ones go last
function Q.Freeze()
  state.frozen = {}
  for i, q in ipairs(state.last) do state.frozen[q.id] = i end
end
function Q.Thaw()
  state.frozen = nil
  Q.Request()
end

--------------------------------------------------
-- Blizzard's tracker: parked while ours is on (shrunk and see-through, never hidden or
-- re-parented: a hide from addon code runs its OnHide tainted; FlareUI's finding)
--------------------------------------------------
local PARKED = 0.001
function Q.ParkBlizzard()
  local t = _G.ObjectiveTrackerFrame
  if not t or InCombatLockdown() then return end
  local setScale = t.SetScaleBase or t.SetScale
  if DB().enabled then
    if math.abs(t:GetScale() - PARKED) > 0.0001 then setScale(t, PARKED) end
    if t:GetAlpha() ~= 0 then t:SetAlpha(0) end
    Q.parked = true
  elseif Q.parked and not ns.FlareTrackerOn() then
    setScale(t, 1)
    t:SetAlpha(1)
    Q.parked = false
  end
end

--------------------------------------------------
-- Clicks
--------------------------------------------------
local function Error(msg)
  if UIErrorsFrame then UIErrorsFrame:AddMessage(msg, 1, 0.82, 0) end
end

-- the quest's header button in Blizzard's (parked) tracker, if it lists the quest
local MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker" }
function Q.BlizzardHeader(questID)
  for _, name in ipairs(MODULES) do
    local module = _G[name]
    local ok, block = false, nil
    if module and module.GetExistingBlock then
      ok, block = pcall(module.GetExistingBlock, module, questID)
    end
    local button = ok and type(block) == "table" and block.HeaderButton
    if button and not button:IsForbidden() then return button end
  end
end

-- a focus or watch change in a fight rebuilds the map's pins tainted: wait for its end
local after = { focus = nil, watch = {} }
local fightWaiter = CreateFrame("Frame")
fightWaiter:SetScript("OnEvent", function(self)
  self:UnregisterEvent("PLAYER_REGEN_ENABLED")
  for id, watch in pairs(after.watch) do
    local watched = Watched(id)
    if watch and not watched and C_QuestLog.GetLogIndexForQuestID(id) then
      C_QuestLog.AddQuestWatch(id)
    elseif not watch and watched then
      C_QuestLog.RemoveQuestWatch(id)
    end
  end
  wipe(after.watch)
  if after.focus then C_SuperTrack.SetSuperTrackedQuestID(after.focus) end
  after.focus = nil
end)

function Q.SetWatched(id, watch)
  if not InCombatLockdown() then
    if watch then C_QuestLog.AddQuestWatch(id) else C_QuestLog.RemoveQuestWatch(id) end
    return
  end
  after.watch[id] = watch and true or false
  fightWaiter:RegisterEvent("PLAYER_REGEN_ENABLED")
end

function Q.ToggleFocus(id)
  local focused = C_SuperTrack.GetSuperTrackedQuestID() == id or after.focus == id
  local to = focused and 0 or id
  if not InCombatLockdown() then
    C_SuperTrack.SetSuperTrackedQuestID(to)
  else
    after.focus = to
    fightWaiter:RegisterEvent("PLAYER_REGEN_ENABLED")
  end
end

local function LinkToChat(id)
  local link = GetQuestLink and GetQuestLink(id)
  if not link then return false end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then
    if not ChatFrameUtil.InsertLink(link) then ChatFrameUtil.OpenChat(link) end
  elseif ChatEdit_InsertLink then
    if not ChatEdit_InsertLink(link) then ChatFrame_OpenChat(link) end
  end
  return true
end

local function ToggleCollapsed(id)
  local c = Char().collapsedQuests
  c[id] = not c[id] or nil
  Q.Render()
end

local function ShowMenu(owner, id)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle(C_QuestLog.GetTitleForQuestID(id) or "?")
    local focused = C_SuperTrack.GetSuperTrackedQuestID() == id
    root:CreateButton(focused and "Stop focusing" or "Focus", function() Q.ToggleFocus(id) end)
    root:CreateButton("Link in chat", function() LinkToChat(id) end)
    local share = root:CreateButton("Share", function() QuestUtil.ShareQuest(id) end)
    share:SetEnabled(IsInGroup() and C_QuestLog.IsPushableQuest(id) or false)
    root:CreateButton(Char().collapsedQuests[id] and "Expand" or "Collapse",
      function() ToggleCollapsed(id) end)
    root:CreateCheckbox("Quest targets", function() return ns.T.IsPicked(id) end,
      function() ns.T.TogglePick(id) end)
    if not Watched(id) then
      root:CreateButton("Track", function() Q.SetWatched(id, true) end)
    else
      root:CreateButton("Untrack", function() Q.SetWatched(id, false) end)
    end
    root:CreateDivider()
    root:CreateButton(BAD .. "Abandon|r", function() QuestMapQuestOptions_AbandonQuest(id) end)
  end)
end

-- a plain left click reaches here only when the secure click-through couldn't cover the line
local function OpenQuest()
  if InCombatLockdown() then
    Error("The quest log can't be opened from the tracker in a fight.")
  else
    Error("Open your quest log to read this quest.")
  end
end

OnLineClick = function(l, button)
  if l.kind == "zone" then
    local z = Char().collapsedZones
    z[l.zone] = not z[l.zone] or nil
    Q.Render()
    return
  end
  local id = l.questID
  if not id then return end
  if button == "MiddleButton" then
    ToggleCollapsed(id)
  elseif button == "RightButton" then
    GameTooltip:Hide()
    ShowMenu(l, id)
  elseif IsShiftKeyDown() then
    if not LinkToChat(id) then Q.SetWatched(id, not Watched(id)) end
  elseif IsControlKeyDown() then
    Q.ToggleFocus(id)
  else
    OpenQuest()
  end
end

-- the secure button over the hovered quest line: Blizzard's header opens map and details
local click
function Q.HideClick()
  if click and click:IsShown() and not InCombatLockdown() then click:Hide() end
end

function Q.ShowClick(l)
  if InCombatLockdown() or not l.questID then return Q.HideClick() end
  local headerButton = Q.BlizzardHeader(l.questID)
  if not headerButton then return Q.HideClick() end
  if not click then
    click = CreateFrame("Button", "MeioQuestsTrackerClick", UIParent, "SecureActionButtonTemplate")
    click:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    click:SetAttribute("useOnKeyDown", false)
    click:SetAttribute("type1", "click")
    -- a modified or other click finds no "type": the line's own handler takes it
    click:SetScript("PostClick", function(self, button)
      if button == "LeftButton" and not IsModifierKeyDown() then return end
      if self.line then OnLineClick(self.line, button) end
    end)
    click:SetScript("OnEnter", function(self)
      if self.line then OnLineEnter(self.line, true) end
    end)
    click:SetScript("OnLeave", function(self)
      if self.line then OnLineLeave(self.line) end
      Q.HideClick()
    end)
    Q.click = click
  end
  local left, right, top, bottom = l:GetLeft(), l:GetRight(), l:GetTop(), l:GetBottom()
  if not (left and right and top and bottom) then return end
  top, bottom = math.min(top, scroll:GetTop() or top), math.max(bottom, scroll:GetBottom() or bottom)
  if top <= bottom then return Q.HideClick() end
  local s = l:GetEffectiveScale() / click:GetEffectiveScale()
  click:SetFrameStrata(frame:GetFrameStrata())
  click:SetFrameLevel(l:GetFrameLevel() + 2)
  click:ClearAllPoints()
  click:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * s, top * s)
  click:SetSize((right - left) * s, (top - bottom) * s)
  click:SetAttribute("clickbutton1", headerButton)
  click.line = l
  click:Show()
end

-- Blizzard's party progress lines for the quest, as FlareUI shows them (finished ones grey)
local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"
local function AddPartyProgress(id)
  if GetNumSubgroupMembers() == 0 or not (C_TooltipInfo and C_TooltipInfo.GetQuestPartyProgress)
  then return end
  local ok, data = pcall(C_TooltipInfo.GetQuestPartyProgress, id, true, true)
  if not (ok and type(data) == "table" and data.lines and #data.lines > 0) then return end
  GameTooltip:AddLine(" ")
  for _, line in ipairs(data.lines) do
    local text = line.leftText
    if type(text) == "string" and not issecret(text) and text ~= "" then
      local r, g, b = 1, 1, 1
      if line.leftColor then r, g, b = line.leftColor:GetRGB() end
      if r == g and g == b and r < 0.9 then
        GameTooltip:AddLine(CHECK .. " " .. text, 0.6, 0.6, 0.6)
      else
        GameTooltip:AddLine(text, r, g, b)
      end
    end
  end
end

local function QuestTooltip(l)
  local id = l.questID
  local q
  for _, x in ipairs(state.last) do if x.id == id then q = x end end
  if not q then return end
  GameTooltip:SetOwner(frame, "ANCHOR_NONE")
  local onRight = (frame:GetCenter() or 0) < (UIParent:GetWidth() / 2)
  if onRight then
    GameTooltip:SetPoint("TOPLEFT", l, "TOPRIGHT", 8, 0)
  else
    GameTooltip:SetPoint("TOPRIGHT", l, "TOPLEFT", -8, 0)
  end
  GameTooltip:SetText(q.title)
  local nf = NORMAL_FONT_COLOR
  if q.level > 0 then GameTooltip:AddDoubleLine("Level", tostring(q.level), nf.r, nf.g, nf.b, 1, 1, 1) end
  GameTooltip:AddDoubleLine("Zone", q.zone, nf.r, nf.g, nf.b, 1, 1, 1)
  local n, D = q.nearest, ns.D
  if n then
    local yards = D.Yards(n.dist)
    local right = yards and (yards .. " " .. (D.Compass(n.spawn, n.zone) or "")) or D.ZoneName(n.zone)
    GameTooltip:AddDoubleLine((q.complete and "Turn in" or "Nearest") .. ": |cffffffff" .. n.name
      .. "|r", right or "", nf.r, nf.g, nf.b, 1, 1, 1)
    if yards and n.zone ~= D.PlayerAreaID() and D.ZoneName(n.zone) then
      GameTooltip:AddLine(D.ZoneName(n.zone), 0.6, 0.6, 0.6)
    end
  else
    local yards = Yards(q)
    if yards then GameTooltip:AddDoubleLine("Distance", yards, nf.r, nf.g, nf.b, 1, 1, 1) end
    if D.Available() and not D.Known(id) then
      GameTooltip:AddLine("Not in Questie's data yet: no spots or turn-in", 0.6, 0.6, 0.6)
    end
  end
  if q.complete then GameTooltip:AddLine("Ready to turn in", 0.5, 1, 0.5) end
  if Q.Forever(id) then GameTooltip:AddLine("New on Forever", 0.4, 0.8, 1) end
  local nextName, after, chainXP = D.Chain(id)
  if nextName then
    GameTooltip:AddDoubleLine("Next: |cffffffff" .. nextName .. "|r",
      after > 1 and ("then %d more"):format(after - 1) or "", nf.r, nf.g, nf.b, 0.6, 0.6, 0.6)
  end
  for _, o in ipairs(q.complete and {} or q.objectives) do
    local text = ObjectiveText(o)
    if text then
      local c = o.finished and 0.6 or 1
      GameTooltip:AddLine(text, c, c, c, true)
    end
  end
  if not q.complete then
    local objectives = D.Known(id) and D.Field("Quest", id, "objectives")
    for _, e in ipairs(type(objectives) == "table" and objectives[3] or {}) do
      local luck = ns.TT.Luck(e[1])
      if luck then
        local text, r, g, b = ns.TT.LuckText(luck)
        local item = D.Field("Item", e[1], "name") or "Item"
        GameTooltip:AddLine(item .. " drops: " .. text, r, g, b, true)
        local detail = IsShiftKeyDown() and ns.TT.LuckDetail(luck)
        if detail then GameTooltip:AddLine(MUTED .. detail .. "|r", 1, 1, 1, true) end
      end
    end
  end
  AddPartyProgress(id)
  local key = ns.I.KeyFor(id)
  if key then GameTooltip:AddLine(MUTED .. "Item on your quest item key: " .. key .. "|r") end
  if IsShiftKeyDown() then
    if nextName and chainXP > 0 then
      GameTooltip:AddLine("Chain XP left: " .. BreakUpLargeNumbers(chainXP), 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(MUTED .. "Click: open in the quest log|r")
    GameTooltip:AddLine(MUTED .. "Shift-click: link in chat|r")
    GameTooltip:AddLine(MUTED .. "Ctrl-click: focus (map arrow)|r")
    GameTooltip:AddLine(MUTED .. "Middle-click: fold|r")
    GameTooltip:AddLine(MUTED .. "Right-click: menu (track, targets, share, abandon)|r")
  elseif not GameTooltip.meioShiftHint then
    GameTooltip:AddLine(MUTED .. "Shift: more|r")
    GameTooltip.meioShiftHint = true
  end
  GameTooltip:Show()
end
Q.QuestTooltip = QuestTooltip

OnLineEnter = function(l, fromClick)
  if not fromClick and l.questID then Q.ShowClick(l) end
  if l.questID then
    state.hover = l
    QuestTooltip(l)
  elseif l.kind == "zone" then
    GameTooltip:SetOwner(l, "ANCHOR_TOP")
    GameTooltip:SetText(l.zone)
    GameTooltip:AddLine("Click: fold or unfold", 1, 1, 1)
    GameTooltip:Show()
  end
end

OnLineLeave = function(l)
  if state.hover == l then state.hover = nil end
  GameTooltip_Hide()
end

--------------------------------------------------
-- Header: drag, minimize, sort menu
--------------------------------------------------
-- a click, the key or the slash command: the player's choice, which auto fold leaves alone
function Q.SetMinimized(on)
  Char().minimized = on and true or nil
  Char().autoMinimized = nil
  Q.Render()
end

function MeioQuests_ToggleFold() Q.SetMinimized(not Char().minimized) end
BINDING_NAME_MEIOQUESTS_FOLD = "Fold or unfold the quest tracker"

-- Auto fold (FlareUI's rules): each folds the tracker on the way in and unfolds it on the way
-- out if it was what folded it. Saved per character, so a /reload in a dungeon still unfolds
-- on leaving.
local INSTANCE = { party = true, raid = true, pvp = true, arena = true }
local function Context()
  local db = DB()
  -- runs in PLAYER_REGEN_DISABLED, before the lockdown: the player is in combat already
  if db.foldCombat and UnitAffectingCombat("player") then return "combat" end
  if db.foldTaxi and UnitOnTaxi("player") then return "taxi" end
  local _, kind = IsInInstance()
  if db.foldInstance and INSTANCE[kind] then return "instance" end
  return "world"
end

function Q.CheckContext(force)
  local context = Context()
  if context == state.context and not force then return end
  state.context = context
  local char = Char()
  if context ~= "world" then
    if not char.minimized then
      char.minimized, char.autoMinimized = true, true
      Q.Render()
    end
  elseif char.autoMinimized then
    char.minimized, char.autoMinimized = nil, nil
    Q.Render()
  end
end

toggle:SetScript("OnClick", function() Q.SetMinimized(not Char().minimized) end)
toggle:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText(Char().minimized and "Show quests" or "Fold to the title")
  GameTooltip:Show()
end)
toggle:SetScript("OnLeave", GameTooltip_Hide)

function Q.SetSort(sort)
  DB().sort = sort
  state.frozen = InCombatLockdown() and state.frozen or nil
  Q.Render()
end

header:SetScript("OnClick", function(self, button)
  if button ~= "RightButton" or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
  MenuUtil.CreateContextMenu(self, function(_, root)
    root:CreateTitle("Sort by")
    for _, s in ipairs(SORTS) do
      root:CreateRadio(SORT_NAMES[s], function() return DB().sort == s end,
        function() Q.SetSort(s) end)
    end
  end)
end)
header:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Quests")
  GameTooltip:AddLine("Drag to move. Right-click: sort by zone, distance, level or progress.",
    1, 1, 1, true)
  GameTooltip:AddLine(MUTED .. "/meioquests: settings|r", 1, 1, 1, true)
  GameTooltip:Show()
end)
header:SetScript("OnLeave", GameTooltip_Hide)

--------------------------------------------------
-- Resize grip: in the bottom corner away from the screen's edge the tracker sits by; the
-- opposite top corner stays put. Out of combat only: the item buttons can't follow.
--------------------------------------------------
local grip = CreateFrame("Button", nil, frame)
grip:SetSize(14, 14)
grip:SetFrameLevel(frame:GetFrameLevel() + 20)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
Q.grip = grip

local function GripOnLeft()
  return (frame:GetCenter() or 0) > (UIParent:GetWidth() / 2)
end

function Q.PlaceGrip()
  local left = GripOnLeft()
  grip:ClearAllPoints()
  grip:SetPoint(left and "BOTTOMLEFT" or "BOTTOMRIGHT", frame, left and 1 or -1, 1)
  -- the art points down-right: mirrored for the left corner
  for _, t in ipairs({ grip:GetNormalTexture(), grip:GetHighlightTexture(),
    grip:GetPushedTexture() }) do
    if left then t:SetTexCoord(1, 0, 0, 1) else t:SetTexCoord(0, 1, 0, 1) end
  end
  grip:SetShown(not Char().minimized)
end

local sizing
local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function SizeToCursor()
  local x, y = GetCursorPosition()
  local s = frame:GetEffectiveScale()
  x, y = x / s, y / s
  local w = sizing.left and (sizing.right - x) or (x - sizing.leftEdge)
  DB().size = { Clamp(math.floor(w + 0.5), MIN_W, MAX_W),
    Clamp(math.floor(sizing.top - y + 0.5), MIN_H, MAX_H) }
  Q.Render()
end

grip:SetScript("OnMouseDown", function()
  if InCombatLockdown() then return end
  local left, right, top = frame:GetLeft(), frame:GetRight(), frame:GetTop()
  if not (left and right and top) then return end
  sizing = { left = GripOnLeft(), leftEdge = left, right = right, top = top, wait = 0 }
  -- held by the top corner that stays
  frame:ClearAllPoints()
  if sizing.left then
    frame:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right, top)
  else
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  end
  grip:SetScript("OnUpdate", function(_, elapsed)
    sizing.wait = sizing.wait - elapsed
    if sizing.wait > 0 then return end
    sizing.wait = 0.05
    SizeToCursor()
  end)
end)

local function StopSizing()
  if not sizing then return end
  grip:SetScript("OnUpdate", nil)
  SizeToCursor()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  DB().point = { point, relPoint, x, y }
  sizing = nil
end
Q.StopSizing = StopSizing
grip:SetScript("OnMouseUp", StopSizing)
grip:SetScript("OnHide", StopSizing)
grip:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Drag to resize")
  GameTooltip:AddLine(MUTED .. "/meioquests reset: size and place back|r")
  GameTooltip:Show()
end)
grip:SetScript("OnLeave", GameTooltip_Hide)

--------------------------------------------------
-- Search: a box over the title; every quest in the log that matches shows, watched or not
--------------------------------------------------
local searchButton = CreateFrame("Button", nil, header)
searchButton:SetSize(14, 14)
searchButton:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
searchButton.icon = searchButton:CreateTexture(nil, "ARTWORK")
searchButton.icon:SetAllPoints()
searchButton.icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
searchButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
sortText:ClearAllPoints()
sortText:SetPoint("RIGHT", searchButton, "LEFT", -4, 0)

local searchBox = CreateFrame("EditBox", "MeioQuestsSearchBox", header, "SearchBoxTemplate")
searchBox:SetAutoFocus(false)
searchBox:SetHeight(18)
searchBox:SetPoint("LEFT", header, "LEFT", PAD + 4, 0)
searchBox:SetPoint("RIGHT", searchButton, "LEFT", -6, 0)
searchBox:SetFrameLevel(header:GetFrameLevel() + 5)
searchBox:Hide()
local matchCount = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
matchCount:SetPoint("RIGHT", searchBox, "RIGHT", -20, 0)
Q.searchButton, Q.searchBox = searchButton, searchBox

local function PaintSearch()
  local on = search.words ~= nil
  searchButton.icon:SetVertexColor(on and 1 or 0.7, on and 0.82 or 0.7, on and 0 or 0.7)
  matchCount:SetText(on and tostring(#state.last) or "")
  if searchBox.SetTextInsets then
    searchBox:SetTextInsets(16, (on and matchCount:GetStringWidth() or 0) + 22, 0, 0)
  end
end
Q.PaintSearch = PaintSearch

-- text as typed; nil or blank clears
function Q.SetSearch(text)
  text = text and text:match("^%s*(.-)%s*$") or ""
  local words = {}
  for word in text:lower():gmatch("%S+") do words[#words + 1] = word end
  if #words == 0 then
    search.text, search.words = nil, nil
  else
    search.text, search.words = text, words
  end
  Q.Render()
end

-- from the slash command: shows the box holding the text
function Q.SearchFor(text)
  if not (text and text:find("%S")) then return Q.CloseSearch() end
  Q.OpenSearch(false)
  searchBox:SetText(text)
  Q.SetSearch(text)
end

function Q.CloseSearch()
  searchBox:SetText("")
  searchBox:ClearFocus()
  searchBox:Hide()
  if search.words then Q.SetSearch(nil) end
end

function Q.OpenSearch(focus)
  -- folded there is no list to narrow
  if Char().minimized then Q.SetMinimized(false) end
  searchBox:Show()
  if focus then searchBox:SetFocus() end
end

searchBox:HookScript("OnTextChanged", function(self, userInput)
  if userInput then Q.SetSearch(self:GetText()) end
end)
searchBox:HookScript("OnEscapePressed", Q.CloseSearch)
searchBox:HookScript("OnEnterPressed", function(self)
  self:ClearFocus()
  if not search.words then Q.CloseSearch() end
end)
searchBox:HookScript("OnEditFocusLost", function(self)
  if not search.words then self:Hide() end
end)
searchBox:HookScript("OnShow", function()
  title:SetAlpha(0)
  sortText:SetAlpha(0)
end)
searchBox:HookScript("OnHide", function()
  title:SetAlpha(1)
  sortText:SetAlpha(1)
end)
-- the template's clear button clears the text without user input
if searchBox.clearButton then
  searchBox.clearButton:HookScript("OnClick", Q.CloseSearch)
end

searchButton:SetScript("OnClick", function()
  GameTooltip:Hide()
  if searchBox:IsShown() or search.words then Q.CloseSearch() else Q.OpenSearch(true) end
end)
searchButton:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Search quests")
  if search.words then
    GameTooltip:AddLine(('Showing quests matching "%s"'):format(search.text), 1, 1, 1, true)
    GameTooltip:AddLine(MUTED .. "Click to clear|r")
  else
    GameTooltip:AddLine("Quest name, zone, objective or who to return to. Every quest in your"
      .. " log that matches shows, watched or not.", 1, 1, 1, true)
    GameTooltip:AddLine(MUTED .. "/meioquests search <words>|r")
  end
  GameTooltip:Show()
end)
searchButton:SetScript("OnLeave", GameTooltip_Hide)

--------------------------------------------------
-- Events
--------------------------------------------------
function Q.Start()
  Q.Place()
  Q.ParkBlizzard()
  Q.CheckContext()
  Q.Render()
  local ev = CreateFrame("Frame")
  for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_ACCEPTED",
    "QUEST_REMOVED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA", "SUPER_TRACKING_CHANGED",
    "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD",
    "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
    "QUEST_TIMERS_CHANGED", "GROUP_ROSTER_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
  end
  ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
      Q.HideClick()
      Q.StopSizing()
      Q.CheckContext()
      Q.Freeze()
    elseif event == "PLAYER_REGEN_ENABLED" then
      Q.ParkBlizzard()
      Q.CheckContext()
      Q.Thaw()
    elseif event == "PLAYER_CONTROL_LOST" or event == "PLAYER_CONTROL_GAINED" then
      -- a flight starts or ends; UnitOnTaxi can lag the event a moment
      Q.CheckContext()
      C_Timer.After(0.5, Q.CheckContext)
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
      Q.ParkBlizzard()
      Q.CheckContext()
      Q.Request()
    else
      Q.Request()
    end
  end)
  -- distances change as you walk: a light redraw while shown and sorted by distance
  C_Timer.NewTicker(2, function()
    if DB().enabled and frame:IsShown() and not Char().minimized then Q.Request() end
    ns.I.UpdateKey()
  end)
  C_Timer.NewTicker(1, Q.UpdateTimers)
  -- Questie's database may finish loading after us
  local api = Questie and Questie.API
  if api and api.RegisterOnReady then pcall(api.RegisterOnReady, Q.Request) end
end

function Q.SetEnabled(on)
  DB().enabled = on
  Q.ParkBlizzard()
  if not on then Q.HideClick() end
  Q.Render()
end
