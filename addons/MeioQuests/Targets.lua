-- Quest targets: one secure button per mob a watched quest asks you to kill (only the picked
-- quests once any are picked), named from the objective text, plus the nearest mobs dropping an item it asks for (QuestieDB, when
-- loaded), each with a raid icon in the list.
-- Secure buttons and their holder can only be made, moved, shown or given a new mob outside
-- combat: in a fight the list keeps its mobs and only counts and colours change.
local _, ns = ...

local MAX = 8
-- droppers per item objective, nearest first: a common item drops from a dozen mobs
local MAX_DROPPERS = 3
-- skull, cross, circle, diamond, triangle, star, moon, square: one per button
local ICONS = { 8, 7, 2, 3, 4, 1, 5, 6 }
-- SetRaidTarget is protected on Forever (ADDON_ACTION_FORBIDDEN even out of combat)
local CAN_MARK = false
local ROW, WIDTH, HEADER = 18, 190, 16
local WHITE, NEAR_OFF, DONE = { 1, 1, 1 }, { 0.7, 0.7, 0.7 }, { 0.5, 0.5, 0.5 }

local issecret = issecretvalue or function() return false end

local T = {
  -- what the buttons show: { name, key, questID, quest, have, need, icon, item }; item is
  -- the quest item it drops, nil for a mob to kill
  list = {},
  byKey = {}, -- lowercase mob name -> entry, current even in combat
  buttons = {},
  pending = false,
  near = {},
}
ns.T = T

local function Watched(questID, logIndex)
  if C_QuestLog.GetQuestWatchType then return C_QuestLog.GetQuestWatchType(questID) ~= nil end
  return IsQuestWatched and IsQuestWatched(logIndex) or false
end

-- the client's own kill line ("%2$d/%3$d %1$s slain" in enUS) as a pattern capturing the
-- name, so other languages lose their word for "slain" too
local killedFormat, killedPattern
local function KilledPattern()
  local f = QUEST_MONSTERS_KILLED
  if f == killedFormat then return killedPattern end
  killedFormat, killedPattern = f, nil
  if type(f) ~= "string" or select(2, f:gsub("%%%d*%$?s", "")) ~= 1 then return end
  local p = f:gsub("%%%d*%$?s", "\1"):gsub("%%%d*%$?d", "\2")
    :gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
    :gsub("\1", "(.-)"):gsub("\2", "%%d+"):gsub("%s+", "%%s*")
  killedPattern = "^%s*" .. p .. "%s*$"
  return killedPattern
end

-- "Mottled Raptor slain: 4/10" -> "Mottled Raptor"; nil for item and event objectives
function T.MobName(objective)
  if not objective or objective.type ~= "monster" then return end
  local text = objective.text
  if type(text) ~= "string" or issecret(text) then return end
  local pattern = KilledPattern()
  local name = pattern and text:match(pattern)
  if name and name ~= "" then return name end
  text = text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
  text = text:gsub("%s+[Ss]lain$", ""):gsub("%s+[Kk]illed$", ""):gsub("^%s+", "")
  if text == "" then return end
  return text
end

-- "3/10 Ghoul Fang" or "Ghoul Fang: 3/10" -> "Ghoul Fang"
function T.ItemName(objective)
  local text = objective and objective.text
  if type(text) ~= "string" or issecret(text) then return end
  text = text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
  return text ~= "" and text or nil
end

-- picked quests (per character): once any are picked, only they get targets; quests no
-- longer in the log drop out
function T.Picks()
  local picks = ns.char.targetQuests
  if not next(picks) then return picks end
  local inLog = {}
  for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
    local info = C_QuestLog.GetInfo(i)
    if info and not info.isHeader and info.questID then inLog[info.questID] = true end
  end
  for id in pairs(picks) do
    if not inLog[id] then picks[id] = nil end
  end
  return picks
end

function T.IsPicked(id) return ns.char.targetQuests[id] == true end

function T.TogglePick(id)
  local picks = ns.char.targetQuests
  picks[id] = not picks[id] or nil
  T.Refresh()
  if ns.Q and ns.Q.Render then ns.Q.Render() end
end

function T.ClearPicks()
  wipe(ns.char.targetQuests)
  T.Refresh()
  if ns.Q and ns.Q.Render then ns.Q.Render() end
end

local function HasTargets(id)
  for _, o in ipairs(C_QuestLog.GetQuestObjectives(id) or {}) do
    if not o.finished and (o.type == "monster" or (o.type == "item" and ns.db.dropTargets)) then
      return true
    end
  end
  return false
end

-- unfinished kill objectives of the picked quests, else the watched ones (all quests with
-- db.allQuests), then the droppers of their unfinished item objectives in the slots left;
-- log order, one entry per mob
function T.Collect()
  local list, seen, items = {}, {}, {}
  local db = ns.db
  local picks = T.Picks()
  local picking = next(picks) ~= nil
  local function Add(name, id, title, o, item)
    local key = name:lower()
    if seen[key] or #list >= MAX then return end
    seen[key] = true
    list[#list + 1] = { name = name, key = key, questID = id, quest = title,
      have = o.numFulfilled, need = o.numRequired, item = item }
    return true
  end
  for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
    local info = C_QuestLog.GetInfo(i)
    local id = info and not info.isHeader and info.questID
    local wanted = false
    if id and id > 0 then
      if picking then wanted = picks[id] else wanted = db.allQuests or Watched(id, i) end
    end
    if id and wanted then
      for _, o in ipairs(C_QuestLog.GetQuestObjectives(id) or {}) do
        if not o.finished and o.type == "monster" then
          local name = T.MobName(o)
          if name then Add(name, id, info.title, o) end
        elseif not o.finished and o.type == "item" and db.dropTargets then
          items[#items + 1] = { id = id, title = info.title, o = o }
        end
      end
    end
  end
  for _, it in ipairs(items) do
    if #list >= MAX then break end
    local item = T.ItemName(it.o)
    local added = 0
    for _, d in ipairs(item and ns.D.Droppers(it.id, it.o) or {}) do
      if added >= MAX_DROPPERS then break end
      if Add(d.name, it.id, it.title, it.o, item) then added = added + 1 end
    end
  end
  return list
end

local function Count(e)
  if type(e.have) ~= "number" or type(e.need) ~= "number" or e.need <= 0 then return "" end
  return e.have .. "/" .. e.need
end

--------------------------------------------------
-- Frames
--------------------------------------------------
local holder = CreateFrame("Frame", "MeioQuestsTargets", UIParent)
holder:SetSize(WIDTH, HEADER)
holder:SetClampedToScreen(true)
holder:SetMovable(true)
holder:Hide()
T.holder = holder

local bg = holder:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.45)

local header = CreateFrame("Frame", nil, holder)
header:SetPoint("TOPLEFT")
header:SetPoint("TOPRIGHT")
header:SetHeight(HEADER)
header:EnableMouse(true)
header:RegisterForDrag("LeftButton")
local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("LEFT", 6, 0)
title:SetText("Quest targets")

-- choosing quests is a plain menu: works in a fight, the list itself waits for its end
function T.PickMenu(owner)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("Targets for these quests")
    local any = false
    for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
      local info = C_QuestLog.GetInfo(i)
      local id = info and not info.isHeader and info.questID
      if id and id > 0 and (T.IsPicked(id) or HasTargets(id)) then
        any = true
        root:CreateCheckbox(info.title or "?", function() return T.IsPicked(id) end,
          function() T.TogglePick(id) end)
      end
    end
    if not any then root:CreateTitle("|cff999999No quest has mobs to kill|r") end
    root:CreateDivider()
    local clear = root:CreateButton(ns.db.allQuests and "Back to all quests"
      or "Back to watched quests", T.ClearPicks)
    clear:SetEnabled(next(ns.char.targetQuests) ~= nil)
  end)
end

local pick = CreateFrame("Button", nil, header)
pick:SetPoint("RIGHT", -4, 0)
pick:SetSize(30, HEADER)
local pickText = pick:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
pickText:SetPoint("RIGHT")
pickText:SetText("Pick")
pick:SetScript("OnClick", function(self) T.PickMenu(self) end)
pick:SetScript("OnEnter", function(self)
  pickText:SetFontObject("GameFontHighlightSmall")
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Pick quests")
  GameTooltip:AddLine("Choose which quests get target buttons. With none picked, your"
    .. " watched quests do.", 1, 1, 1, true)
  GameTooltip:Show()
end)
pick:SetScript("OnLeave", function()
  pickText:SetFontObject("GameFontDisableSmall")
  GameTooltip:Hide()
end)
holder.title, holder.pick = title, pick

local empty = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
empty:SetPoint("TOPLEFT", 6, -HEADER - 3)
empty:SetText("Nothing left to kill in your picks")
empty:Hide()
header:SetScript("OnDragStart", function()
  if InCombatLockdown() then return end
  holder:StartMoving()
end)
header:SetScript("OnMouseUp", function(self, button)
  if button == "RightButton" then T.PickMenu(self) end
end)
header:SetScript("OnDragStop", function()
  holder:StopMovingOrSizing()
  local point, _, relPoint, x, y = holder:GetPoint(1)
  ns.db.point = { point, relPoint, x, y }
end)
header:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Quest targets")
  GameTooltip:AddLine("Click a mob to target it when it's near. Drag here to move.", 1, 1, 1,
    true)
  GameTooltip:AddLine("Right-click or Pick: choose which quests get targets.", 1, 1, 1, true)
  GameTooltip:AddLine("|cff999999/meioquests: settings|r", 1, 1, 1, true)
  GameTooltip:Show()
end)
header:SetScript("OnLeave", GameTooltip_Hide)

function T.Place()
  if InCombatLockdown() then
    T.pending = true
    return
  end
  holder:ClearAllPoints()
  local p = ns.db.point
  if p then
    holder:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    holder:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -260)
  end
end

local function ButtonTooltip(self)
  local e = self.entry
  if not e then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(e.name)
  local nf = NORMAL_FONT_COLOR
  GameTooltip:AddDoubleLine("Quest", e.quest or "", nf.r, nf.g, nf.b, 1, 1, 1)
  local c = Count(e)
  if e.item then
    GameTooltip:AddDoubleLine("Drops", e.item .. (c ~= "" and " " .. c or ""), nf.r, nf.g, nf.b,
      1, 1, 1)
  elseif c ~= "" then
    GameTooltip:AddDoubleLine("Slain", c, nf.r, nf.g, nf.b, 1, 1, 1)
  end
  GameTooltip:AddLine(T.near[e.key] and "Near you" or "|cff999999Not near you|r", 1, 1, 1)
  GameTooltip:AddLine("Click: target it", 1, 1, 1)
  if ns.db.mark and CAN_MARK then
    GameTooltip:AddLine("Mouse over one to mark it |T" .. "Interface\\TargetingFrame\\UI-"
      .. "RaidTargetingIcon_" .. e.icon .. ":0|t", 1, 1, 1)
  end
  GameTooltip:Show()
end

local function NewButton(i)
  local b = CreateFrame("Button", "MeioQuestsTarget" .. i, holder, "SecureActionButtonTemplate")
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "macro")
  b:SetSize(WIDTH, ROW)
  b:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -HEADER - (i - 1) * ROW)
  b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(14, 14)
  b.icon:SetPoint("LEFT", 4, 0)
  b.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
  b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.count:SetPoint("RIGHT", -6, 0)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
  b.text:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
  b.text:SetJustifyH("LEFT")
  b.text:SetWordWrap(false)
  b:SetScript("OnEnter", ButtonTooltip)
  b:SetScript("OnLeave", GameTooltip_Hide)
  b:Hide()
  return b
end

-- one key (Key Bindings > AddOns > MeioQuests) targets the first mob in the list that is near:
-- /targetexact only changes the target when it finds one, so lines run last-wins, list reversed
local anyButton = CreateFrame("Button", "MeioQuestsTargetAny", UIParent,
  "SecureActionButtonTemplate")
anyButton:RegisterForClicks("AnyUp", "AnyDown")
anyButton:SetAttribute("type", "macro")
T.anyButton = anyButton
BINDING_HEADER_MEIOQUESTS = "MeioQuests"
_G["BINDING_NAME_CLICK MeioQuestsTargetAny:LeftButton"] =
  "Target a quest mob (first in the list that's near)"

-- names and counts only: safe in combat (font strings and textures aren't protected)
local function Paint(b)
  local e = b.entry
  local done = e.done
  local colour = done and DONE or (T.near[e.key] and WHITE or NEAR_OFF)
  b.text:SetText(e.name)
  b.text:SetTextColor(colour[1], colour[2], colour[3])
  b.count:SetText(done and "done" or Count(e))
  b.count:SetTextColor(colour[1], colour[2], colour[3])
  b.icon:SetShown(ns.db.mark)
  local col, row = (e.icon - 1) % 4, math.floor((e.icon - 1) / 4)
  b.icon:SetTexCoord(col / 4, (col + 1) / 4, row / 4, (row + 1) / 4)
  b.icon:SetDesaturated(done)
end

-- out of combat: give each button its mob, show what's needed, size the holder
local function Rebuild(list)
  T.list = list
  local picking = next(ns.char.targetQuests) ~= nil
  local show = ns.db.buttons and (#list > 0 or picking)
  local n = 0
  for _ in pairs(ns.char.targetQuests) do n = n + 1 end
  title:SetText(picking and ("Quest targets: " .. n .. " picked") or "Quest targets")
  empty:SetShown(picking and #list == 0)
  for i, e in ipairs(list) do
    e.icon = ICONS[i]
    local b = T.buttons[i] or NewButton(i)
    T.buttons[i] = b
    b.entry = e
    b:SetAttribute("macrotext", "/targetexact " .. e.name)
    Paint(b)
    b:Show()
  end
  for i = #list + 1, #T.buttons do
    T.buttons[i].entry = nil
    T.buttons[i]:SetAttribute("macrotext", nil)
    T.buttons[i]:Hide()
  end
  local lines = {}
  for i = #list, 1, -1 do lines[#lines + 1] = "/targetexact " .. list[i].name end
  anyButton:SetAttribute("macrotext", #lines > 0 and table.concat(lines, "\n") or nil)
  holder:SetHeight(HEADER + math.max(#list, picking and 1 or 0) * ROW + 2)
  holder:SetShown(show)
end

-- in combat: same mobs, fresh counts; a mob whose objective finished greys out
local function Repaint(list)
  local fresh = {}
  for _, e in ipairs(list) do fresh[e.key] = e end
  for _, b in ipairs(T.buttons) do
    local e = b.entry
    if e and b:IsShown() then
      local now = fresh[e.key]
      if now then e.have, e.need, e.done = now.have, now.need, false else e.done = true end
      Paint(b)
    end
  end
end

function T.Refresh()
  local list = T.Collect()
  T.byKey = {}
  for i, e in ipairs(list) do
    T.byKey[e.key] = e
    e.icon = ICONS[i]
  end
  if InCombatLockdown() then
    -- marks follow the buttons' icons; a mob new in this fight gets no mark until it ends
    for _, b in ipairs(T.buttons) do
      local e = b.entry
      local now = e and T.byKey[e.key]
      if now then now.icon = e.icon end
    end
    for key, e in pairs(T.byKey) do
      local onButton = false
      for _, b in ipairs(T.buttons) do
        if b.entry and b.entry.key == key and b:IsShown() then onButton = true end
      end
      if not onButton then T.byKey[key] = nil end
    end
    T.pending = true
    Repaint(list)
    return
  end
  T.pending = false
  Rebuild(list)
end

function T.RepaintAll()
  for _, b in ipairs(T.buttons) do
    if b.entry and b:IsShown() then Paint(b) end
  end
end

--------------------------------------------------
-- Near: a quest mob's nameplate is up
--------------------------------------------------
function T.ScanPlates()
  local near = {}
  for _, plate in ipairs(C_NamePlate and C_NamePlate.GetNamePlates() or {}) do
    local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
    local name = unit and UnitName(unit)
    if name and not issecret(name) and not UnitIsDead(unit) then near[name:lower()] = true end
  end
  T.near = near
  T.RepaintAll()
end

--------------------------------------------------
-- Raid mark on mouseover
--------------------------------------------------
local function MayMark()
  if IsInRaid() then return false end
  return not IsInGroup() or UnitIsGroupLeader("player")
end

function T.MarkMouseover()
  if not CAN_MARK or not ns.db.mark or not MayMark() then return end
  local unit = "mouseover"
  if not UnitExists(unit) or UnitIsDead(unit) or UnitPlayerControlled(unit) then return end
  if not UnitCanAttack("player", unit) then return end
  if UnitIsTapDenied and UnitIsTapDenied(unit) then return end
  local name = UnitName(unit)
  if not name or issecret(name) then return end
  local e = T.byKey[name:lower()]
  if not e or not e.icon then return end
  local current = GetRaidTargetIndex(unit)
  if issecret(current) or current then return end
  -- don't pull the mark off the one you're fighting
  local onTarget = GetRaidTargetIndex("target")
  local same = UnitIsUnit("target", unit)
  if not issecret(onTarget) and not issecret(same) and onTarget == e.icon
    and UnitExists("target") and not UnitIsDead("target") and not same then
    return
  end
  SetRaidTarget(unit, e.icon)
end
