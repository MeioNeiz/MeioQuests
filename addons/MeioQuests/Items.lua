-- Quest item buttons beside the tracker's quests, and the quest item key. Secure buttons sit
-- on UIParent by screen position, as FlareUI's tracker places them (MIT, Copyright (c)
-- FlareUI authors): a protected frame anchors only to UIParent, and can't be made, moved,
-- shown, hidden or given an item in a fight. So in a fight they keep their place and work;
-- the layout catches up when it ends.
local _, ns = ...
local Q, D = ns.Q, ns.D

local I = {}
ns.I = I
local SIZE, GAP = 20, 3
local KEY_BINDING = "CLICK MeioQuestsItemKey:LeftButton"
local canaccess = canaccessallvalues or function() return true end

local buttons, shown = {}, 0
function I.Shown() return shown > 0 end

local function OnEnter(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  if self.fromLog and GameTooltip.SetQuestLogSpecialItem then
    GameTooltip:SetQuestLogSpecialItem(self.logIndex)
  else
    GameTooltip:SetItemByID(self.itemID)
  end
  GameTooltip:Show()
end

local function Button(i)
  local b = buttons[i]
  if b then return b end
  b = CreateFrame("Button", "MeioQuestsItem" .. i, UIParent, "SecureActionButtonTemplate")
  b:SetSize(SIZE, SIZE)
  b:SetFrameStrata("MEDIUM")
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "item")
  b.icon = b:CreateTexture(nil, "BACKGROUND")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
  b.cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
  b.cooldown:SetAllPoints()
  local texts = CreateFrame("Frame", nil, b)
  texts:SetAllPoints()
  texts:SetFrameLevel(b:GetFrameLevel() + 3)
  b.count = texts:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  b.count:SetPoint("BOTTOMRIGHT", -1, 1)
  b:SetScript("OnEnter", OnEnter)
  b:SetScript("OnLeave", GameTooltip_Hide)
  b:Hide()
  buttons[i] = b
  return b
end
I.buttons = buttons

function I.UpdateCooldowns()
  for i = 1, shown do
    local b = buttons[i]
    local start, duration, enable = C_Container.GetItemCooldown(b.itemID)
    if start and canaccess(start, duration, enable) then
      CooldownFrame_Set(b.cooldown, start, duration, enable)
    end
  end
end

-- one button per quest line with an item, outside the tracker on the side facing the
-- screen's middle, level with the quest's name; only lines inside the scrolled view
local dirty = false
function I.Update()
  if InCombatLockdown() then
    dirty = true
    return
  end
  dirty = false
  local db, frame, scroll = ns.db.tracker, Q.frame, Q.scroll
  local used = 0
  if db.enabled and db.itemButtons and frame:IsShown() and scroll:IsShown() then
    local onRight = (frame:GetCenter() or 0) > UIParent:GetWidth() / 2
    local edge = onRight and frame:GetLeft() or frame:GetRight()
    local viewTop, viewBottom = scroll:GetTop(), scroll:GetBottom()
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    for _, l in ipairs(Q.lines) do
      local top = l:IsShown() and l.kind == "quest" and l:GetTop()
      local index = top and C_QuestLog.GetLogIndexForQuestID(l.questID)
      local itemID, texture, charges, fromLog
      if index then itemID, texture, charges, fromLog = D.QuestItem(index, l.questID) end
      if itemID and edge and viewTop and top <= viewTop + 1 and top - SIZE / s >= viewBottom - 1 then
        used = used + 1
        local b = Button(used)
        if b.itemID ~= itemID then
          b.itemID = itemID
          b:SetAttribute("item", "item:" .. itemID)
        end
        b.icon:SetTexture(texture or 134400)
        b.logIndex, b.fromLog, b.questID = index, fromLog, l.questID
        b.count:SetText((charges and charges > 1) and tostring(charges) or "")
        b:ClearAllPoints()
        if onRight then
          b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", (edge - GAP) * s, top * s + 2)
        else
          b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (edge + GAP) * s, top * s + 2)
        end
        b:Show()
      end
    end
  end
  for i = used + 1, #buttons do
    buttons[i]:Hide()
    buttons[i].itemID = nil
    buttons[i]:SetAttribute("item", nil)
  end
  shown = used
  I.UpdateCooldowns()
end

local waiter = CreateFrame("Frame")
waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
waiter:RegisterEvent("BAG_UPDATE_COOLDOWN")
waiter:RegisterEvent("SPELL_UPDATE_COOLDOWN")
waiter:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_REGEN_ENABLED" then
    if dirty then I.Update() end
    I.UpdateKey()
  else
    I.UpdateCooldowns()
  end
end)

--------------------------------------------------
-- Quest item key (Key Bindings > AddOns > MeioQuests): uses the item of the nearest quest
-- that has one, tracked or not. In a fight it keeps the item it had when the fight began.
--------------------------------------------------
BINDING_HEADER_MEIOQUESTS = BINDING_HEADER_MEIOQUESTS or "MeioQuests"
_G["BINDING_NAME_" .. KEY_BINDING] = "Use the nearest quest's item"

local key = CreateFrame("Button", "MeioQuestsItemKey", UIParent, "SecureActionButtonTemplate")
key:RegisterForClicks("AnyUp", "AnyDown")
key:SetAttribute("type", "item")
key:Hide()
local keyed = {}
I.keyed = keyed

-- nearest by yards; quests nothing can place come after, in log order
local function NearestItemQuest()
  local bestQuest, bestItem, bestDist
  for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
    local info = C_QuestLog.GetInfo(i)
    local id = info and not info.isHeader and info.questID
    local itemID = id and id > 0 and D.QuestItem(i, id)
    if itemID then
      local dist = Q.Where(id)
      if not bestQuest or dist < bestDist then bestQuest, bestItem, bestDist = id, itemID, dist end
    end
  end
  return bestQuest, bestItem
end

function I.UpdateKey()
  if InCombatLockdown() then return end
  local questID, itemID = NearestItemQuest()
  if itemID == keyed.itemID and questID == keyed.questID then return end
  keyed.questID, keyed.itemID = questID, itemID
  key:SetAttribute("item", itemID and ("item:" .. itemID) or nil)
end

-- the bound key's name when this quest's item is on it
function I.KeyFor(questID)
  if keyed.questID ~= questID then return nil end
  local k = GetBindingKey(KEY_BINDING)
  return k and GetBindingText(k, "KEY_") or nil
end
