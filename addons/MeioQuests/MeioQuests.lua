local ADDON, ns = ...
local T, Q, P = ns.T, ns.Q, ns.P

local DEFAULTS = { buttons = false, mark = true, allQuests = false, dropTargets = true,
  questColours = true, pinStyle = "icons", focusedOnly = false, whereToGo = false }
local PIN_STYLES = { icons = true, dots = true }
local TRACKER_DEFAULTS = { sort = "zone", showUntracked = false, showLevel = true,
  colorNames = true, hideFinished = false, completedLast = true, focusedFirst = true,
  showDistance = true, itemButtons = true, foreverStar = true, foldInstance = false,
  foldCombat = false, foldTaxi = false }
local PREFIX = "|cffb090ffMeioQuests:|r "

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg) end
ns.Print = Print
local function Cmd(text) return "|cffffd100" .. text .. "|r" end
local function OnOff(v) return v and "|cff80ff80on|r" or "|cffff8080off|r" end

local function FlareTrackerOn()
  local profile = FlareUI and FlareUI.db and FlareUI.db.profile
  local t = profile and profile.objectivetracker
  return t ~= nil and t.enabled ~= false
end
ns.FlareTrackerOn = FlareTrackerOn

-- Questie draws its own map and minimap pins and tooltip lines: ours start off beside it
local function QuestieOn()
  local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
  return loaded and loaded("Questie") and true or false
end

local function Fill(t, defaults)
  for k, v in pairs(defaults) do
    if t[k] == nil then t[k] = v end
  end
end

local function InitDB()
  MeioQuestsDB = type(MeioQuestsDB) == "table" and MeioQuestsDB or {}
  MeioQuestsCharDB = type(MeioQuestsCharDB) == "table" and MeioQuestsCharDB or {}
  local db, char = MeioQuestsDB, MeioQuestsCharDB
  Fill(db, DEFAULTS)
  -- once for everyone when the target list became off by default
  if not db.buttonsOffOnce then db.buttons, db.buttonsOffOnce = false, true end
  db.tracker = type(db.tracker) == "table" and db.tracker or {}
  Fill(db.tracker, TRACKER_DEFAULTS)
  char.collapsedZones = char.collapsedZones or {}
  char.collapsedQuests = char.collapsedQuests or {}
  char.town = type(char.town) == "table" and char.town or {}
  char.targetQuests = type(char.targetQuests) == "table" and char.targetQuests or {}
  ns.db, ns.char = db, char
end

-- quest events come in bursts: one refresh per burst
local queued = false
local function QueueRefresh()
  if queued then return end
  queued = true
  C_Timer.After(0.2, function()
    queued = false
    ns.TT.Invalidate()
    T.Refresh()
    P.Refresh()
    ns.M.Refresh()
  end)
end

local function AfterCombat(what)
  return InCombatLockdown() and (" " .. what .. " after the fight") or ""
end

local function ResetPosition()
  ns.db.point = nil
  ns.db.tracker.point = nil
  ns.db.tracker.size = nil
  T.Place()
  Q.Place()
  Q.Render()
end

-- every on/off option once: Settings checkbox and slash toggle share key, words and effect
local TOGGLES = {
  { cmd = "tracker", key = "enabled", tracker = true, label = "Quest tracker",
    help = "the quest tracker", apply = function(on) Q.SetEnabled(on) end,
    tip = "Your watched quests in a window of ours, by zone, distance, level or progress."
      .. " Click a quest to open it, Shift-click to link it, Ctrl-click to focus it,"
      .. " right-click for a menu. Hides Blizzard's tracker while on." },
  { cmd = "untracked", key = "showUntracked", tracker = true, label = "Untracked quests",
    help = "untracked quests too, after the watched ones", apply = Q.Render,
    tip = "List every quest in your log; the ones you don't watch come after the rest." },
  { cmd = "level", key = "showLevel", tracker = true, label = "Quest level",
    help = "level before each quest", apply = Q.Render,
    tip = "The quest's level in brackets before its name: [24] Ormer's Revenge." },
  { cmd = "colour", key = "colorNames", tracker = true, label = "Difficulty colour",
    help = "quest names coloured by difficulty", apply = Q.Render,
    tip = "Quest names in the quest log's colours: grey too easy, green, yellow, orange, red."
  },
  { cmd = "finished", key = "hideFinished", tracker = true, label = "Hide finished",
    help = "hide objectives you have finished", apply = Q.Render,
    tip = "Objectives you have finished leave the list instead of turning grey." },
  { cmd = "distance", key = "showDistance", tracker = true, label = "Quest distances",
    help = "yards to each quest's next spot", apply = Q.Render,
    tip = "Yards to where each quest goes next at the right of its name, the nearest in white:"
      .. " the nearest mob, object or turn-in NPC from Questie's data, else the game's own"
      .. " distance. Hover a quest for the spot's name and direction." },
  { cmd = "items", key = "itemButtons", tracker = true, label = "Item buttons",
    help = "a button for each quest's usable item", apply = Q.Render,
    after = "shows or hides",
    tip = "A button beside each quest with an item to use: the quest log's own, or one from"
      .. " Questie's data that is in your bags. Click it to use the item. Changes wait until a"
      .. " fight ends. Key Bindings > AddOns > MeioQuests: one key uses the nearest quest's"
      .. " item." },
  { cmd = "star", key = "foreverStar", tracker = true, label = "Forever star",
    help = "a star on quests new on Forever", apply = Q.Render,
    tip = "A star after the name of quests Forever added, which Classic never had (quest ID"
      .. " 60000 and up). Questie may not know them yet." },
  { cmd = "instance", key = "foldInstance", tracker = true, label = "Fold in instances",
    help = "fold the tracker in dungeons, raids and battlegrounds",
    apply = function() Q.CheckContext(true) end,
    tip = "Fold the tracker to its title in dungeons, raids, battlegrounds and arenas, and"
      .. " unfold it as you leave. Unfolding it yourself keeps it open." },
  { cmd = "combat", key = "foldCombat", tracker = true, label = "Fold in a fight",
    help = "fold the tracker while you fight", apply = function() Q.CheckContext(true) end,
    tip = "Fold the tracker to its title as a fight starts and unfold it as it ends. Item"
      .. " buttons that are showing stay beside it until the fight ends." },
  { cmd = "taxi", key = "foldTaxi", tracker = true, label = "Fold on a flight",
    help = "fold the tracker on a flight path", apply = function() Q.CheckContext(true) end,
    tip = "Fold the tracker to its title on a flight path and unfold it as you land." },
  { cmd = "map", key = "mapPins", label = "Map pins", section = "Map",
    help = "quest pins on the world map", apply = P.Refresh,
    tip = "Pins on the world map where each quest in your log goes next: a skull for mobs to"
      .. " kill, a bag for items to loot, a hand for things to use, a ? at the turn-in once"
      .. " it's done. From Questie's data (QuestieDB). Hover a pin for the quest, click to"
      .. " open it, Shift-click for a waypoint. Off at first while Questie is loaded, which"
      .. " draws its own." },
  { cmd = "minimap", key = "minimapPins", label = "Minimap pins",
    help = "quest pins on the minimap", apply = function() ns.M.Refresh() end,
    tip = "The same pins on the minimap around you, turning with it. Hover a pin for the"
      .. " quest; clicks still ping the minimap. Off at first while Questie is loaded, which"
      .. " draws its own." },
  { cmd = "available", key = "availablePins", label = "Quests to pick up",
    help = "a ! at each quest giver with a quest for you", apply = function()
      P.Refresh()
      ns.M.Refresh()
    end,
    tip = "A yellow ! on the zone map and minimap at each quest giver with a quest you can"
      .. " take now (your race, class and level, quests before it done); grey when it's too"
      .. " low to be worth it. Hover for the quests. From Questie's data (QuestieDB). Off at"
      .. " first while Questie is loaded, which draws its own." },
  { cmd = "focused", key = "focusedOnly", label = "Focused quest only",
    help = "only the focused quest's pins while one is focused", apply = function()
      P.Refresh()
      ns.M.Refresh()
    end,
    tip = "While a quest is focused (Ctrl-click it in the tracker), the map and minimap show"
      .. " only its pins: its mobs, loot, things to use and turn-in. The ! of quests to pick"
      .. " up and town folk stay. With no quest focused, every quest shows. Off at first." },
  { cmd = "questcolours", key = "questColours", label = "Quest colours",
    help = "one colour per quest on its map and minimap pins", apply = function()
      P.Refresh()
      ns.M.Refresh()
    end,
    tip = "Each quest's skulls, bags and hands get a disc in a colour of their own, the same"
      .. " every session, so you can tell which pins belong together. The ? at a turn-in, the"
      .. " ! at a quest giver and town folk keep their own look." },
  { cmd = "buttons", key = "buttons", label = "Target buttons", section = "Quest targets",
    help = "target buttons for your quest mobs", apply = T.Refresh, after = "shows or hides",
    tip = "A small list with a button for each mob your watched quests ask you to kill: click"
      .. " one to target it when it's near. Pick on its title (or right-click it) chooses"
      .. " which quests get targets. Drag the list by its title. Changes wait until a"
      .. " fight ends. Key Bindings > AddOns > MeioQuests: one key targets the first mob in"
      .. " the list that's near. Off at first." },
  { cmd = "mark", key = "mark", label = "Raid icons in the list",
    help = "a raid icon beside each mob in the target list", apply = T.RepaintAll,
    tip = "A raid icon (skull, cross, circle...) beside each mob in the target list, so rows"
      .. " are easy to tell apart. Forever doesn't let addons put raid marks on mobs, so the"
      .. " mobs themselves stay unmarked." },
  { cmd = "all", key = "allQuests", label = "All quests",
    help = "target buttons for all quests, not just watched", apply = T.Refresh,
    after = "list changes",
    tip = "List the mobs of every quest in your log, not only the quests you watch, while no"
      .. " quests are picked. The list holds 8 mobs at most." },
  { cmd = "drops", key = "dropTargets", label = "Quest drop mobs",
    help = "target buttons for mobs dropping a quest item", apply = T.Refresh,
    after = "list changes",
    tip = "Also list the mobs that drop an item your quests ask for, the 3 nearest per item,"
      .. " from Questie's data (QuestieDB). Their tooltip names the item. Nothing without"
      .. " QuestieDB." },
  { cmd = "tooltips", key = "tooltips", label = "Quest lines", section = "Tooltips",
    help = "your quests on mob, object and item tooltips", apply = function() end,
    tip = "Mob, object and item tooltips list the quests in your log that need them, with your"
      .. " progress: mobs to kill, mobs and chests that drop a quest item, things to use, the"
      .. " quest items, and the quest an item starts. Off at first while Questie is loaded,"
      .. " which adds its own." },
  { cmd = "where", key = "whereToGo", label = "Where to go", section = "Quest details",
    help = "where to go for each objective in the quest details",
    apply = function() ns.W.Refresh() end,
    tip = "In the quest details on the world map, under the objectives: the mobs, chests,"
      .. " objects and vendors each objective comes from, at their nearest spot with zone,"
      .. " coords and yards, from Questie's data (QuestieDB). Click one for a waypoint and"
      .. " its zone on the map; right-click, or the Wowhead button, for a Wowhead link to"
      .. " copy." },
}

-- town folk: per character, a group of toggles after the map's
local TOWN = {
  classTrainer = { on = true, help = "your class trainer",
    tip = "Your class's trainers, where you learn new spells and ranks." },
  flight = { on = true, help = "flight masters",
    tip = "Flight masters of your side and neutral ones. Left out on maps where the game"
      .. " already draws its own flight points." },
  inn = { on = true, help = "innkeepers", tip = "Innkeepers, to set your hearthstone." },
  bank = { on = true, help = "bankers", tip = "Bankers, for your bank." },
  repair = { on = true, help = "vendors who repair", tip = "Vendors who repair your gear." },
  trainers = { on = false, help = "profession, weapon and other trainers",
    tip = "Profession, weapon, riding and pet trainers. Cities have many." },
  vendors = { on = false, help = "every vendor",
    tip = "Every vendor: food, drink, reagents, ammo, trade goods and the rest. Cities have"
      .. " many." },
}
do
  local at
  for i, t in ipairs(TOGGLES) do
    if t.key == "questColours" then at = i end
  end
  for i, k in ipairs(ns.TF.KINDS) do
    local w = TOWN[k.key]
    table.insert(TOGGLES, at + i, { cmd = k.cmd, key = k.key, town = true, label = k.label,
      section = i == 1 and "Town folk" or nil, help = w.help .. " on the map and minimap",
      apply = function()
        P.Refresh()
        ns.M.Refresh()
      end,
      tip = w.tip .. " On the zone map and minimap, from Questie's data (QuestieDB); also in"
        .. " the map's filter menu at its top right. Hover for the name, Shift-click for a"
        .. " waypoint. For this character only. Off at first while Questie is loaded, which"
        .. " has its own." })
  end
end

local function Store(t)
  if t.town then return ns.char.town end
  return t.tracker and ns.db.tracker or ns.db
end

local function Default(t)
  if t.town then return TOWN[t.key].on and not QuestieOn() end
  if t.key == "enabled" then return not FlareTrackerOn() end
  if t.key == "mapPins" or t.key == "minimapPins" or t.key == "availablePins"
    or t.key == "tooltips" then
    return not QuestieOn()
  end
  if t.tracker then return TRACKER_DEFAULTS[t.key] end
  return DEFAULTS[t.key]
end

local function SetToggle(t, on)
  Store(t)[t.key] = on
  t.apply(on)
end

local function SetSort(sort)
  Q.SetSort(sort)
end

local function RedrawPins()
  P.Refresh()
  ns.M.Refresh()
end

local function SetPinStyle(style)
  ns.db.pinStyle = style
  RedrawPins()
end

local PIN_STYLE_TIP = "How the pins of mobs, loot and things to use look on the map and"
  .. " minimap. Icons: a skull, bag or hand (on a quest colour disc if Quest colours is on)."
  .. " Dots: a small round dot in the quest's colour, as pfQuest draws them (gold with Quest"
  .. " colours off). The ? and ! keep their icons."

--------------------------------------------------
-- Settings
--------------------------------------------------
local category
local function RegisterSettings()
  if category or not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
  local layout
  category, layout = Settings.RegisterVerticalLayoutCategory("MeioQuests")
  local function Section(name, tip)
    if layout and CreateSettingsListSectionHeaderInitializer then
      layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name, tip))
    end
  end
  local function Checkbox(t)
    local s = Settings.RegisterAddOnSetting(category, "MEIOQUESTS_" .. t.cmd:upper(), t.key,
      Store(t), Settings.VarType.Boolean, t.label, Default(t))
    s:SetValueChangedCallback(function(_, value) t.apply(value) end)
    local tip = t.tip
    if t.key == "enabled" and FlareTrackerOn() then
      tip = tip .. " FlareUI's quest tracker is on too: FlareUI Settings > Quest Tracker"
        .. " turns it off."
    end
    Settings.CreateCheckbox(category, s, tip)
  end

  Section("Quest tracker")
  Checkbox(TOGGLES[1])
  local sort = Settings.RegisterAddOnSetting(category, "MEIOQUESTS_SORT", "sort", ns.db.tracker,
    Settings.VarType.String, "Sort by", TRACKER_DEFAULTS.sort)
  sort:SetValueChangedCallback(function(_, value) SetSort(value) end)
  Settings.CreateDropdown(category, sort, function()
    local options = Settings.CreateControlTextContainer()
    options:Add("zone", "Zone", "Under the quest log's zone headings, your zone first.")
    options:Add("distance", "Distance", "Nearest first, where the game knows the distance.")
    options:Add("level", "Level", "Lowest level first.")
    options:Add("progress", "Progress", "Furthest along first.")
    return options:GetData()
  end, "The order of quests in the tracker. Also on a right-click on its title.")
  for i = 2, #TOGGLES do
    local t = TOGGLES[i]
    if t.section then Section(t.section) end
    Checkbox(t)
    if t.key == "questColours" then
      local style = Settings.RegisterAddOnSetting(category, "MEIOQUESTS_PINS", "pinStyle",
        ns.db, Settings.VarType.String, "Pin style", DEFAULTS.pinStyle)
      style:SetValueChangedCallback(RedrawPins)
      Settings.CreateDropdown(category, style, function()
        local options = Settings.CreateControlTextContainer()
        options:Add("icons", "Icons", "A skull, bag or hand per spot.")
        options:Add("dots", "Dots", "A round dot in the quest's colour, as pfQuest.")
        return options:GetData()
      end, PIN_STYLE_TIP)
    end
  end

  if layout and CreateSettingsButtonInitializer then
    layout:AddInitializer(CreateSettingsButtonInitializer("Position", "Reset position",
      ResetPosition, "Put the tracker (place and size) and the quest target list back as they"
        .. " start.",
      true))
  end
  Settings.RegisterAddOnCategory(category)
end

local function OpenSettings()
  if not category then return false end
  Settings.OpenToCategory(category:GetID())
  return true
end

function MeioQuests_OnAddonCompartmentClick()
  OpenSettings()
end

--------------------------------------------------
-- Events
--------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == ADDON then InitDB() end
  elseif event == "PLAYER_LOGIN" then
    -- first run: ours stands in only when FlareUI's tracker isn't already there
    if ns.db.tracker.enabled == nil then ns.db.tracker.enabled = not FlareTrackerOn() end
    if ns.db.mapPins == nil then ns.db.mapPins = not QuestieOn() end
    for _, key in ipairs({ "minimapPins", "availablePins", "tooltips" }) do
      if ns.db[key] == nil then ns.db[key] = not QuestieOn() end
    end
    for _, t in ipairs(TOGGLES) do
      if t.town and ns.char.town[t.key] == nil then ns.char.town[t.key] = Default(t) end
    end
    local ok, err = pcall(RegisterSettings)
    if not ok then geterrorhandler()(err) end
    T.Place()
    T.Refresh()
    Q.Start()
    P.Start()
    ns.M.Start()
    ns.TT.Start()
    ns.W.Start()
    local function Redraw()
      P.Refresh()
      ns.M.Refresh()
    end
    ns.A.OnReady(Redraw)
    ns.TF.OnReady(Redraw)
    local byKey = {}
    for _, t in ipairs(TOGGLES) do
      if t.town then byKey[t.key] = t end
    end
    ns.TF.AddToMapMenu(function(k) return ns.char.town[k.key] end,
      function(k, on) SetToggle(byKey[k.key], on) end)
    for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED",
      "PLAYER_LEVEL_UP" }) do
      pcall(self.RegisterEvent, self, e)
    end
    for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED",
      "PLAYER_REGEN_ENABLED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED",
      "NAME_PLATE_UNIT_REMOVED", "PLAYER_ENTERING_WORLD", "SUPER_TRACKING_CHANGED" }) do
      pcall(self.RegisterEvent, self, e)
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if T.pending then
      T.Place()
      T.Refresh()
    end
  elseif event == "SUPER_TRACKING_CHANGED" then
    if ns.db.focusedOnly then RedrawPins() end
  elseif event == "UPDATE_MOUSEOVER_UNIT" then
    T.MarkMouseover()
  elseif event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
    -- the removed plate is still listed during its event
    C_Timer.After(0, T.ScanPlates)
  else
    if event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED"
      or event == "PLAYER_LEVEL_UP" then
      ns.A.Invalidate()
    end
    QueueRefresh()
  end
end)

--------------------------------------------------
-- Slash command
--------------------------------------------------
local function Help()
  local function Line(cmd, what)
    DEFAULT_CHAT_FRAME:AddMessage("  " .. Cmd(cmd) .. " - " .. what)
  end
  local function Section(name) DEFAULT_CHAT_FRAME:AddMessage("|cff999999" .. name .. "|r") end
  Print("a quest tracker, quest and town folk pins on the map, and target buttons for your"
    .. " quest mobs")
  Line("/meioquests", "open the settings")
  Section("Quest tracker")
  Line("/meioquests tracker on||off", "the quest tracker (now "
    .. OnOff(ns.db.tracker.enabled) .. ")")
  Line("/meioquests sort zone||distance||level||progress", "quest order (now "
    .. ns.db.tracker.sort .. ")")
  Line("/meioquests fold", "fold the tracker to its title, or unfold it (also a key)")
  Line("/meioquests search <words>", "only quests matching every word; no words: all again")
  for i = 2, #TOGGLES do
    local t = TOGGLES[i]
    if t.section then Section(t.section) end
    Line("/meioquests " .. t.cmd .. " on||off", t.help .. " (now " .. OnOff(Store(t)[t.key])
      .. ")")
    if t.key == "questColours" then
      Line("/meioquests pins icons||dots", "how quest pins look (now " .. ns.db.pinStyle .. ")")
    end
  end
  Line("/meioquests reset", "put the tracker (place and size) and the target list back")
  DEFAULT_CHAT_FRAME:AddMessage("  Settings: Esc > Options > AddOns > MeioQuests ("
    .. Cmd("/meioquests settings") .. ")")
end

SLASH_MEIOQUESTS1 = "/meioquests"
SlashCmdList.MEIOQUESTS = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
  if cmd == "search" then
    Q.SearchFor((msg or ""):match("^%s*%S+%s*(.-)%s*$"))
    return
  end
  local on = arg == "on"
  local isToggle = arg == "on" or arg == "off"
  if cmd == "" or cmd == "settings" or cmd == "options" then
    if not OpenSettings() then Help() end
    return
  elseif cmd == "help" or cmd == "?" then
    Help()
    return
  elseif cmd == "sort" and Q.sortNames[arg] then
    SetSort(arg)
    Print("quests sorted by " .. arg)
    return
  elseif cmd == "pins" and PIN_STYLES[arg] then
    SetPinStyle(arg)
    Print("pin style " .. arg)
    return
  elseif cmd == "fold" then
    Q.SetMinimized(not ns.char.minimized)
    return
  elseif cmd == "reset" then
    ResetPosition()
    Print("tracker and target list back as they start" .. AfterCombat("list moves"))
    return
  end
  for _, t in ipairs(TOGGLES) do
    if cmd == t.cmd and isToggle then
      SetToggle(t, on)
      Print(t.label:lower() .. " " .. OnOff(on) .. (t.after and AfterCombat(t.after) or ""))
      return
    end
  end
  Print(('unknown command "%s"'):format(cmd))
  Help()
end
