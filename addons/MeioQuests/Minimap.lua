-- Quest pins on the minimap: the world map's spots (Data.lua's groups) placed by world yards
-- around the player. Placement maths after HereBeDragons-Pins-2.0 by Nevcairiel (BSD).
-- Frames of our own on Minimap; nothing of Minimap is written. A 1 s ticker finds the pins
-- near the player; the per-frame placement runs only while some are.
local _, ns = ...
local D, P = ns.D, ns.P
local issecret = issecretvalue or function() return false end
local M = {}
ns.M = M

-- spots of one quest and kind closer than this make one pin
local MERGE_YD = 15
-- spots farther than this from the player are skipped until the next near pass
local NEAR_YD = 600
local SIZE = 12

-- yards across the minimap's radius by zoom, for clients without C_Minimap.GetViewRadius
local RADIUS = {
  indoor = { [0] = 150, 120, 90, 60, 40, 25 },
  outdoor = { [0] = 233 + 1 / 3, 200, 166 + 2 / 3, 133 + 1 / 6, 100, 66 + 2 / 3 },
}
-- round quadrants per GetMinimapShape(): { upper-left, lower-left, upper-right, lower-right }
local SHAPES = {
  ["SQUARE"] = { false, false, false, false },
  ["CORNER-TOPLEFT"] = { true, false, false, false },
  ["CORNER-TOPRIGHT"] = { false, false, true, false },
  ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
  ["CORNER-BOTTOMRIGHT"] = { false, false, false, true },
  ["SIDE-LEFT"] = { true, true, false, false },
  ["SIDE-RIGHT"] = { false, false, true, true },
  ["SIDE-TOP"] = { true, false, true, false },
  ["SIDE-BOTTOM"] = { false, true, false, true },
  ["TRICORNER-TOPLEFT"] = { true, true, true, false },
  ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
  ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
  ["TRICORNER-BOTTOMRIGHT"] = { false, true, true, true },
}

local function On() return ns.db and ns.db.minimapPins end

local spots -- every pin's data for the log, built lazily; nil = rebuild
local near = {} -- data within NEAR_YD of the player at the last near pass
local frames, used = {}, 0
local driver = CreateFrame("Frame")
local ticker
local last = {}

-- every pin's data: a, b world yards (west, north), place the instance
function M.Build()
  if not D.Available() then return {} end
  return P.Collect(D.SpotWorld, MERGE_YD, 1, ns.db.availablePins, ns.TF.Groups())
end

local function OnEnter(self)
  local shown = {}
  for i = 1, used do
    if frames[i]:IsShown() then shown[#shown + 1] = frames[i] end
  end
  P.Tooltip(self, "ANCHOR_LEFT", P.Near(self, shown))
end

local function Frame(i)
  local f = frames[i]
  if f then return f end
  f = CreateFrame("Frame", nil, Minimap)
  f.Icon = f:CreateTexture(nil, "ARTWORK")
  f.Icon:SetAllPoints()
  f.Border = f:CreateTexture(nil, "BACKGROUND", nil, 0)
  f.Disc = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  for _, t in ipairs({ f.Border, f.Disc }) do
    t:SetPoint("CENTER")
    t:Hide()
  end
  -- hover only: clicks fall through to the minimap's ping
  if f.EnableMouseMotion then f:EnableMouseMotion(true) else f:EnableMouse(true) end
  f:SetScript("OnEnter", OnEnter)
  f:SetScript("OnLeave", GameTooltip_Hide)
  frames[i] = f
  return f
end

local function HideAll()
  for i = 1, used do
    frames[i]:Hide()
    frames[i].data = nil
  end
  used = 0
end

local function Radius()
  if C_Minimap and C_Minimap.GetViewRadius then return C_Minimap.GetViewRadius() end
  local zoom = Minimap.GetZoom and Minimap:GetZoom() or 0
  local inside = IsIndoors and IsIndoors() and "indoor" or "outdoor"
  return RADIUS[inside][zoom] or RADIUS.outdoor[0]
end

local function Facing()
  if GetCVar("rotateMinimap") ~= "1" then return 0 end
  local facing = GetPlayerFacing and GetPlayerFacing()
  if facing and issecret(facing) then return nil end
  return facing
end

-- place every near pin; skipped when nothing moved since the last frame
local function Place(force)
  local px, py, instance = D.PlayerWorld()
  local facing = Facing()
  if not (px and facing) then
    HideAll()
    return
  end
  local radius = Radius()
  local w, h = Minimap:GetWidth() / 2, Minimap:GetHeight() / 2
  if not force and px == last.x and py == last.y and facing == last.facing
    and radius == last.radius and w == last.w then
    return
  end
  last.x, last.y, last.facing, last.radius, last.w = px, py, facing, radius, w
  local shape = GetMinimapShape and SHAPES[GetMinimapShape() or "ROUND"]
  local sin, cos = math.sin(facing), math.cos(facing)
  local n = 0
  for _, d in ipairs(near) do
    if d.place == instance then
      local dx, dy = px - d.a, py - d.b
      if facing ~= 0 then dx, dy = dx * cos - dy * sin, dx * sin + dy * cos end
      local fx, fy = dx / radius, dy / radius
      local round = true
      if shape and dx ~= 0 and dy ~= 0 then
        local q = dx < 0 and 1 or 3
        round = shape[dy < 0 and q or q + 1]
      end
      local dist = round and (fx * fx + fy * fy) or math.max(fx * fx, fy * fy)
      -- 0.9: keep the icon off the minimap's border
      if dist <= 0.81 then
        n = n + 1
        local f = Frame(n)
        if f.data ~= d then
          local size = SIZE * (P.SCALE[d.kind] or 1)
          f.data = d
          f:SetSize(size, size)
          P.Paint(f, d, size)
          f:SetFrameLevel(Minimap:GetFrameLevel() + 5 + (P.LAYER[d.kind] or 0))
        end
        f:ClearAllPoints()
        f:SetPoint("CENTER", Minimap, "CENTER", fx * w, -fy * h)
        f:Show()
      end
    end
  end
  for i = n + 1, used do
    frames[i]:Hide()
    frames[i].data = nil
  end
  used = n
end
M.Place = Place

local function OnUpdate() Place() end

-- which spots are near enough to place each frame; drives the per-frame update
local function NearPass()
  near = {}
  local px, py, instance = D.PlayerWorld()
  if On() and px and Minimap:IsVisible() then
    if not spots then
      local ok, built = pcall(M.Build)
      if not ok then geterrorhandler()(built) end
      spots = ok and built or {}
    end
    local reach = math.max(NEAR_YD, Radius() * 2)
    for _, d in ipairs(spots) do
      if d.place == instance and math.abs(px - d.a) + math.abs(py - d.b) < reach then
        near[#near + 1] = d
      end
    end
  end
  driver:SetScript("OnUpdate", #near > 0 and OnUpdate or nil)
  Place(true)
end
M.NearPass = NearPass

function M.Start()
  if ticker or not Minimap then return end
  ticker = C_Timer.NewTicker(1, NearPass)
  NearPass()
end

-- the quest log changed or the toggle flipped
function M.Refresh()
  spots = nil
  if ticker then NearPass() end
end
