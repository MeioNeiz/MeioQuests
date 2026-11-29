-- Town folk on the zone map and minimap: class trainer, flight masters, innkeepers, bankers,
-- repair, trainers and vendors, from QuestieDB's NPC flags and subnames (public API). Every
-- NPC is read once, spread over frames, the first time a kind is on; which kinds show is
-- per character. Ideas from Questie's town folk menu; none of its code.
local _, ns = ...
local D = ns.D
local TF = {}
ns.TF = TF

local PER_FRAME = 500
local TRACKING = "Interface\\Minimap\\Tracking\\"
-- an NPC that is several of these shows as the first one that's on
TF.KINDS = {
  { key = "classTrainer", flag = "TRAINER", cmd = "classtrainer", label = "Class trainer",
    icon = TRACKING .. "Class" },
  { key = "flight", flag = "FLIGHT_MASTER", cmd = "flight", label = "Flight masters",
    icon = TRACKING .. "FlightMaster" },
  { key = "inn", flag = "INNKEEPER", cmd = "inn", label = "Innkeepers",
    icon = TRACKING .. "Innkeeper" },
  { key = "bank", flag = "BANKER", cmd = "bank", label = "Bankers", icon = TRACKING .. "Banker" },
  { key = "repair", flag = "REPAIR", cmd = "repair", label = "Repair",
    icon = TRACKING .. "Repair" },
  { key = "trainers", flag = "TRAINER", cmd = "trainers", label = "Trainers",
    icon = TRACKING .. "Profession" },
  { key = "vendors", flag = "VENDOR", cmd = "vendors", label = "Vendors",
    icon = "Interface\\GossipFrame\\VendorGossipIcon" },
}
local BY_KEY = {}
for _, k in ipairs(TF.KINDS) do BY_KEY[k.key] = k end
TF.BY_KEY = BY_KEY

local index -- { { id, flags, sub }, ... } of friendly NPCs with a flag we show, once built
local building
local listeners = {}

local function Lib()
  local lib = rawget(_G, "LibQuestieDB")
  return D.Available() and lib or nil
end

local function On(key) return ns.char and ns.char.town and ns.char.town[key] end

function TF.AnyOn()
  for _, k in ipairs(TF.KINDS) do
    if On(k.key) then return true end
  end
  return false
end

local function Flags()
  local lib = Lib()
  local enum = lib and lib.Enum and lib.Enum.npcFlags
  if type(enum) ~= "table" then return nil end
  local out, wanted = {}, 0
  for _, k in ipairs(TF.KINDS) do
    local bit_ = enum[k.flag]
    if bit_ then
      out[k.key] = bit_
      wanted = bit.bor(wanted, bit_)
    end
  end
  return out, wanted
end

-- as Data.lua's Friendly: no side means everyone may talk to them
local function FriendlySide(side)
  if not side or side == "AH" then return true end
  local mine = UnitFactionGroup("player")
  return (side == "A" and mine == "Alliance") or (side == "H" and mine == "Horde")
end

local function Scan()
  local lib = Lib()
  local _, wanted = Flags()
  local ids = wanted and lib.Npc.GetAllIds and lib.Npc.GetAllIds() or {}
  local out = {}
  for i, id in ipairs(ids) do
    local v = lib.Npc.GetAll(id, { "npcFlags", "friendlyToFaction", "subName" })
    local flags = v and v[1]
    if type(flags) == "number" and bit.band(flags, wanted) ~= 0 and FriendlySide(v[2]) then
      out[#out + 1] = { id = id, flags = flags, sub = type(v[3]) == "string" and v[3] or nil }
    end
    if i % PER_FRAME == 0 then coroutine.yield() end
  end
  return out
end

local function Build()
  building = coroutine.create(Scan)
  local driver = CreateFrame("Frame")
  driver:SetScript("OnUpdate", function(self)
    local ok, result = coroutine.resume(building)
    if not ok then
      geterrorhandler()(result)
      result = {}
    elseif coroutine.status(building) ~= "dead" then
      return
    end
    index = result
    self:SetScript("OnUpdate", nil)
    building = nil
    for _, fn in ipairs(listeners) do
      local fine, err = pcall(fn)
      if not fine then geterrorhandler()(err) end
    end
  end)
end

function TF.OnReady(fn) listeners[#listeners + 1] = fn end

-- lowercased class names in the client's language, both genders; mine marks the player's
local function ClassNames()
  local _, mine = UnitClass("player")
  local out = {}
  for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
    for file, name in pairs(names) do
      if type(name) == "string" and name ~= "" then
        out[#out + 1] = { name = name:lower(), mine = file == mine }
      end
    end
  end
  return out
end

-- "mine", "other" (another class's trainer) or nil (a profession, weapon or riding trainer)
local function TrainerClass(sub, classes)
  if not sub then return nil end
  sub = sub:lower()
  local found
  for _, c in ipairs(classes) do
    if sub:find(c.name, 1, true) then
      if c.mine then return "mine" end
      found = "other"
    end
  end
  return found
end

-- spawns without the ones inside dungeons (-1): town folk stand in towns
local function Outdoors(spawns)
  if type(spawns) ~= "table" then return nil end
  local out, any = {}, false
  for areaID, list in pairs(spawns) do
    for _, s in ipairs(type(list) == "table" and list or {}) do
      if s[1] and s[2] and s[1] >= 0 and s[2] >= 0 then
        out[areaID] = out[areaID] or {}
        table.insert(out[areaID], s)
        any = true
      end
    end
  end
  return any and out or nil
end

-- { kind = "town", town, label, icon, npcID, name, sub, spawns } per NPC of a kind that's on;
-- skip[key]: kinds left out (flight masters where Blizzard's map shows its own). Starts the
-- scan on first need and gives {} until it's done.
function TF.Groups(skip)
  local out = {}
  if not (TF.AnyOn() and Lib()) then return out end
  if not index then
    if not building then Build() end
    return out
  end
  local flags = Flags()
  if not flags then return out end
  local classes = ClassNames()
  for _, npc in ipairs(index) do
    for _, k in ipairs(TF.KINDS) do
      local f = flags[k.key]
      if On(k.key) and not (skip and skip[k.key]) and f and bit.band(npc.flags, f) ~= 0 then
        local fits = true
        if k.flag == "TRAINER" then
          local class = TrainerClass(npc.sub, classes)
          if k.key == "classTrainer" then fits = class == "mine" else fits = class == nil end
        end
        if fits then
          local spawns = Outdoors(D.Field("Npc", npc.id, "spawns"))
          local name = D.Field("Npc", npc.id, "name")
          if spawns and name then
            out[#out + 1] = { kind = "town", town = k.key, label = k.label, icon = k.icon,
              npcID = npc.id, name = name, sub = npc.sub, spawns = spawns }
          end
          break
        end
      end
    end
  end
  return out
end

--------------------------------------------------
-- The world map's tracking menu (the filter button at its top right) gets the same toggles
--------------------------------------------------
function TF.AddToMapMenu(isOn, set)
  if not (Menu and Menu.ModifyMenu) then return end
  function TF.MapMenu(_, root)
    root:CreateDivider()
    root:CreateTitle("Town folk")
    for _, k in ipairs(TF.KINDS) do
      root:CreateCheckbox(k.label, function() return isOn(k) end, function()
        set(k, not isOn(k))
        return MenuResponse and MenuResponse.Refresh
      end)
    end
  end
  Menu.ModifyMenu("MENU_WORLD_MAP_TRACKING", TF.MapMenu)
end
