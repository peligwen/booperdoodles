-- Fish a lil: the on-screen marker.
-- Addons can't see water or pin anything to a spot in the 3D world, so this
-- sits at a fixed place on screen (drag it with /fal move to where your casts
-- usually land). It shows:
--   * the fishing icon while a tap of Interact will cast,
--   * your lure's icon when the next tap will put a new lure on,
--   * a filling ring while you hold Interact (pole on / weapons back),
--   * a red blink after a cast that missed the water.
-- Once the bobber is out the game's own interact icon takes over, right on it.

local ADDON, ns = ...

local Marker = {}
ns.Marker = Marker

local SIZE = 40
local DEFAULT_POS = { "CENTER", "CENTER", 0, 80 }
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local FALLBACK_ICON = "Interface\\Icons\\Trade_Fishing"

local f
local unlocked = false
local fishingIcon

local function ItemIcon(id)
  local getIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
  return id and getIcon(id) or nil
end

local function FishingIcon()
  if not fishingIcon and C_Spell and C_Spell.GetSpellTexture then
    for _, id in ipairs({ 7620, 131474 }) do
      fishingIcon = C_Spell.GetSpellTexture(id)
      if fishingIcon then break end
    end
  end
  return fishingIcon or FALLBACK_ICON
end

local function KeyText()
  local key = ns.state.keys and ns.state.keys[1]
  if not key then return "" end
  return GetBindingText(key, true) or key
end

local function SavePosition()
  local point, _, relPoint, x, y = f:GetPoint(1)
  ns.db.markerPos = { point, relPoint, x, y }
end

local function RestorePosition()
  local p = ns.db.markerPos or DEFAULT_POS
  f:ClearAllPoints()
  f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

-- Clip a texture to a circle, inset from the marker's edge.
local function Circle(region, inset)
  local mask = f:CreateMaskTexture()
  mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  for _, r in ipairs({ mask, region }) do
    r:SetPoint("TOPLEFT", inset, -inset)
    r:SetPoint("BOTTOMRIGHT", -inset, inset)
  end
  region:AddMaskTexture(mask)
end

function Marker.Create()
  if f then return end
  f = CreateFrame("Frame", "FishALilMarker", UIParent)
  f:SetSize(SIZE, SIZE)
  f:SetFrameStrata("LOW")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:Hide()

  local rim = f:CreateTexture(nil, "BACKGROUND")
  rim:SetColorTexture(0, 0, 0, 0.6)
  Circle(rim, 0)

  local icon = f:CreateTexture(nil, "ARTWORK")
  Circle(icon, 3)
  f.icon = icon

  -- The ring that fills while you hold Interact.
  local ring = CreateFrame("Cooldown", nil, f)
  ring:SetPoint("TOPLEFT", 3, -3)
  ring:SetPoint("BOTTOMRIGHT", -3, 3)
  ring:SetSwipeTexture(CIRCLE)
  ring:SetSwipeColor(0.45, 0.85, 1, 0.65)
  ring:SetDrawEdge(false)
  ring:SetDrawBling(false)
  ring:SetHideCountdownNumbers(true)
  ring:SetReverse(true)
  f.ring = ring

  local key = f:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  key:SetPoint("BOTTOMRIGHT", 4, -2)
  f.key = key

  local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  text:SetPoint("TOP", f, "BOTTOM", 0, -3)
  f.text = text

  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePosition()
  end)

  RestorePosition()
end

-- What the marker should show right now: icon, label, and when a hold began.
local function Content()
  local st = ns.state
  if unlocked then return FishingIcon(), "drag me, then /fal move" end
  if not (ns.db.enabled and ns.db.marker) or st.combat then return nil end

  if ns.HoldShowing() then
    local h = st.hold
    if h.kind == "equip" then
      return ItemIcon(st.pole) or FishingIcon(), "hold: pole on", h.start
    end
    local w = ns.cdb.weapons
    local weapon = w and ItemIcon(w.mh or w.oh)
    return weapon or FishingIcon(), weapon and "hold: weapons back" or "hold: pole away", h.start
  end

  if st.mode == "cast" then
    if st.lureState == "reapply" then
      return ItemIcon(ns.cdb.lure) or FishingIcon(), "tap: new lure"
    elseif st.lureState == "none" then
      return FishingIcon(), "no lure"
    end
    return FishingIcon(), nil
  end
end

function Marker.Update()
  if not f then return end
  local icon, label, holdStart = Content()
  if not icon then
    f.ringStart = nil
    f.ring:Clear()
    f:Hide()
    return
  end

  f.icon:SetTexture(icon)
  if GetTime() < ns.state.flashUntil then
    f.icon:SetVertexColor(1, 0.35, 0.35)
    label = "no water there"
  else
    f.icon:SetVertexColor(1, 1, 1)
  end
  f.key:SetText(unlocked and "" or KeyText())
  f.text:SetText(label or "")
  if holdStart then
    if f.ringStart ~= holdStart then
      f.ringStart = holdStart
      f.ring:SetCooldown(holdStart, ns.db.holdSeconds)
    end
  else
    f.ringStart = nil
    f.ring:Clear()
  end
  f:Show()
end

-- A cast that didn't land in fishable water.
function Marker.Flash()
  ns.state.flashUntil = GetTime() + 1.5
  Marker.Update()
  C_Timer.After(1.6, Marker.Update)
end

function Marker.ToggleMove()
  if not f then return false end
  unlocked = not unlocked
  f:EnableMouse(unlocked)
  if unlocked then f:RegisterForDrag("LeftButton") end
  Marker.Update()
  return unlocked
end

function Marker.ResetPosition()
  if not f then return end
  ns.db.markerPos = nil
  RestorePosition()
end
