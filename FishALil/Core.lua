-- Fish a lil
-- With a fishing pole in your main hand, a tap of your Interact key casts
-- Fishing whenever there's nothing else for it to interact with. The bobber is
-- an interactable too, so the same key hooks the catch: tap, wait, tap, repeat.
--
--   * Hold Interact (1.5s) to put your pole on. Hold it again to put your
--     weapons back. They also go back on by themselves when you walk off,
--     mount up or a fight starts.
--   * Lures: put the first one on yourself. If it wears off while you fish,
--     the next tap puts on another of the same kind; tap again to cast.
--     Casting with no lure on gets a one-time heads-up.
--   * While the bobber is out, the Interact key's reach is stretched so it can
--     find the bobber, and put back as soon as the cast ends.
--
-- Type /fal for the options.

local ADDON, ns = ...

local DEFAULTS = {
  enabled = true,
  autoEquip = true,     -- hold Interact to put the pole on, and again to take it off
  swapBack = true,      -- weapons back on when you leave, mount or fight
  lure = true,          -- re-apply your lure when it wears off; warn when there's none
  marker = true,        -- the on-screen fishing marker
  bobberAssist = true,  -- longer Interact reach while the bobber is out
  holdSeconds = 1.5,    -- how long a long press is
}

local HOLD_SHOW_AFTER = 0.2     -- the hold ring stays hidden for ordinary taps
local TAP_MAX = 0.6             -- a press longer than this never casts, even if let go early
local LEAVE_YARDS = 40          -- this far from your last cast and the weapons go back on
local LEAVE_MOVING_SECONDS = 6  -- where positions aren't available: this long on the move
local SNAPSHOT_DELAY = 1        -- let a gear change settle before remembering your weapons
local SLOT_MH, SLOT_OH = 16, 17
local CAST_BUTTON = "FishALilCastButton"

-- Interact-key settings used while the bobber is out. Each is only ever
-- raised, and put back the moment the cast ends.
local BOBBER_CVARS = {
  SoftTargetInteractRange = 30,  -- the bobber lands past the default reach
  SoftTargetIconGameObject = 1,  -- interact icon over the bobber
  SoftTargetIconInteract = 1,
}

-- Fishing ranks (Apprentice to Artisan), plus the modern single spell.
local FISHING_SPELL_IDS = { 7620, 7731, 7732, 18248, 131474 }

-- Lures we can recognize in your bags before you've used one. Any other lure
-- is learned the first time you put it on.
local KNOWN_LURES = {
  [6529] = true,  -- Shiny Bauble
  [6530] = true,  -- Nightcrawlers
  [6532] = true,  -- Bright Baubles
  [6533] = true,  -- Aquadynamic Fish Attractor
  [6811] = true,  -- Aquadynamic Fish Lens
  [7307] = true,  -- Flesh Eating Worm
}

local CLASS_WEAPON = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
local SUBCLASS_POLE = (Enum and Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole) or 20

local GetSpellName = (C_Spell and C_Spell.GetSpellName) or function(id) return (GetSpellInfo(id)) end
local IsSpellKnown = (C_SpellBook and C_SpellBook.IsSpellKnown) or IsSpellKnown
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount
local GetItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local EquipItemByName = (C_Item and C_Item.EquipItemByName) or EquipItemByName
local NumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
local NumFreeSlots = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
local SlotItemID = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
local BagInventoryID = (C_Container and C_Container.ContainerIDToInventoryID) or ContainerIDToInventoryID
local GetCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
local SetCVar = (C_CVar and C_CVar.SetCVar) or SetCVar
local GetCVarBool = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool

local LAST_BAG = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4

-- Session state (nothing here is saved).
local st = {
  mode = nil,           -- "cast" while a tap of Interact casts (or puts on a lure), else nil
  applied = nil,        -- signature of the override bindings in place
  keys = {},            -- the Interact key(s)
  applying = false,     -- in the middle of changing our bindings
  hold = { active = false, start = 0, kind = nil, fired = false, shown = false },
  pressStart = nil,     -- when the cast button saw the key go down
  suppressRelease = false,  -- the next release must not cast (it ended a long press)
  channeling = false,   -- Fishing channel (bobber out)
  channelEndedAt = 0,
  combat = false,
  anchor = nil,         -- where you last cast, or put the pole on
  movingSince = nil,
  pole = nil,           -- item ID of the pole to put on
  knowsFishing = false,
  nextSwapTry = 0,
  snapGen = 0,
  quietSnapUntil = 0,
  flashUntil = 0,
  lureSeen = false,     -- your lure was on the pole this session, so topping it up is fair game
  lureWasOn = false,
  lureLeftAtTick = 0,
  lureState = nil,
  lureWarned = false,
}
ns.state = st

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

function ns.Print(msg, ...)
  if select("#", ...) > 0 then msg = msg:format(...) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff7fd8ffFish a lil|r: " .. msg)
end
local Print = ns.Print

local function IsSecret(v)
  return issecretvalue ~= nil and issecretvalue(v)
end

-- A yes/no the game won't let us read counts as "yes", so we stay out of the way.
local function Yes(v)
  if IsSecret(v) then return true end
  return v and true or false
end

local fishingIDs = {}
for _, id in ipairs(FISHING_SPELL_IDS) do fishingIDs[id] = true end

local fishingName
function ns.FishingName()
  if not fishingName then
    for _, id in ipairs(FISHING_SPELL_IDS) do
      fishingName = GetSpellName(id)
      if fishingName then break end
    end
  end
  return fishingName
end

function ns.KnowsFishing()
  if IsSpellKnown then
    for _, id in ipairs(FISHING_SPELL_IDS) do
      local ok, known = pcall(IsSpellKnown, id)
      if ok and known then return true end
    end
  end
  -- Name lookups only resolve spells that are in your spellbook.
  local name = ns.FishingName()
  if name and C_Spell and C_Spell.GetSpellInfo then
    return C_Spell.GetSpellInfo(name) ~= nil
  end
  return false
end

function ns.IsFishingSpell(spellID)
  if not spellID or IsSecret(spellID) then return false end
  if fishingIDs[spellID] then return true end
  local name = GetSpellName(spellID)
  return name ~= nil and name == ns.FishingName()
end

local function IsPole(item)
  if not item then return false end
  local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(item)
  return classID == CLASS_WEAPON and subclassID == SUBCLASS_POLE
end
ns.IsPole = IsPole

function ns.PoleEquipped()
  return IsPole(GetInventoryItemID("player", SLOT_MH))
end

local function EachBagItem(fn)
  for bag = 0, LAST_BAG do
    for slot = 1, (NumSlots(bag) or 0) do
      local id = SlotItemID(bag, slot)
      if id and fn(id, bag, slot) then return id, bag, slot end
    end
  end
end

local function FindInBags(wanted)
  local _, bag, slot = EachBagItem(function(id) return id == wanted end)
  return bag, slot
end

local function InBags(id)
  return id ~= nil and (GetItemCount(id) or 0) > 0
end

-- The pole to put on: the one you used last, else the best one you carry.
function ns.FindPole()
  local best, bestScore
  EachBagItem(function(id)
    if IsPole(id) then
      local score = (id == ns.cdb.pole) and 100000 or (select(4, GetItemInfo(id)) or 0)
      if not bestScore or score > bestScore then best, bestScore = id, score end
    end
  end)
  return best
end

function ns.ItemName(id)
  return GetItemInfo(id) or ("item " .. id)
end

function ns.Position()
  local y, x, _, instance = UnitPosition("player")
  if not y or IsSecret(y) then return nil end
  return { x = x, y = y, instance = instance }
end

local function Moving()
  local speed = GetUnitSpeed("player")
  if IsSecret(speed) then return false end
  return (speed or 0) > 0 or (IsFalling ~= nil and IsFalling() == true)
end

local function DialogOpen()
  return st.gossipOpen or st.questOpen
end

local function Busy()
  return DialogOpen() or UnitIsDeadOrGhost("player") or IsMounted() or UnitOnTaxi("player")
    or (UnitInVehicle ~= nil and UnitInVehicle("player"))
end

-- Would the Interact key do something on its own right now?
function ns.SomethingToInteract()
  if Yes(UnitExists("softinteract")) then return true end
  if UnitIsGameObject and Yes(UnitIsGameObject("softinteract")) then return true end
  -- An NPC or lootable corpse you have targeted and are standing next to.
  if UnitExists("target") and not UnitIsPlayer("target") and Yes(UnitIsInInteractRange("target")) then
    if (UnitIsInteractable and Yes(UnitIsInteractable("target")))
      or (UnitHasLootInteraction and Yes(UnitHasLootInteraction("target"))) then
      return true
    end
  end
  return false
end

function ns.InteractKeys()
  local keys = {}
  -- Read the plain binding table, so our own overrides never show up here.
  local index = C_KeyBindings and C_KeyBindings.GetBindingIndex and C_KeyBindings.GetBindingIndex("INTERACTTARGET")
  if index and GetBinding then
    local _, _, key1, key2 = GetBinding(index)
    if key1 and key1 ~= "" then keys[#keys + 1] = key1 end
    if key2 and key2 ~= "" then keys[#keys + 1] = key2 end
  end
  if #keys == 0 then
    for _, key in ipairs({ GetBindingKey("INTERACTTARGET") }) do keys[#keys + 1] = key end
  end
  return keys
end

---------------------------------------------------------------------------
-- Weapons in and out
---------------------------------------------------------------------------

-- Remember what you're holding so it can go back on later.
-- A pole is never remembered as "your weapons".
function ns.SnapshotWeapons()
  if CursorHasItem() or IsInventoryItemLocked(SLOT_MH) or IsInventoryItemLocked(SLOT_OH) then return end
  local mh = GetInventoryItemID("player", SLOT_MH)
  if IsPole(mh) then return end
  local oh = GetInventoryItemID("player", SLOT_OH)
  ns.cdb.weapons = (mh or oh) and { mh = mh, oh = oh } or nil
end

function ns.EquipPole()
  local pole = st.pole or ns.FindPole()
  if not pole or InCombatLockdown() then return end
  ns.SnapshotWeapons()
  st.quietSnapUntil = GetTime() + 3
  EquipItemByName(pole, SLOT_MH)
end

-- Pole off, weapons on. Returns true if a swap was started.
function ns.SwapBack(reason)
  if InCombatLockdown() or not ns.PoleEquipped() then return false end
  st.anchor = nil
  local w = ns.cdb.weapons
  if not w then return false end
  local started = false
  if w.mh and InBags(w.mh) then
    EquipItemByName(w.mh, SLOT_MH)
    started = true
  end
  if w.oh and GetInventoryItemID("player", SLOT_OH) ~= w.oh and InBags(w.oh) then
    EquipItemByName(w.oh, SLOT_OH)
    started = true
    -- An off-hand can bounce while a two-handed pole is still coming off; try once more.
    C_Timer.After(0.8, function()
      if not InCombatLockdown() and GetInventoryItemID("player", SLOT_OH) ~= w.oh and InBags(w.oh) then
        EquipItemByName(w.oh, SLOT_OH)
      end
    end)
  end
  return started
end

-- Pole into your bags, for when there are no weapons to put back.
function ns.StowPole()
  if InCombatLockdown() or not ns.PoleEquipped() then return false end
  for bag = 0, LAST_BAG do
    local free, family = NumFreeSlots(bag)
    if (free or 0) > 0 and (family or 0) == 0 then
      PickupInventoryItem(SLOT_MH)
      if bag == 0 then PutItemInBackpack() else PutItemInBag(BagInventoryID(bag)) end
      return true
    end
  end
  Print("No room in your bags for the pole.")
  return false
end

-- Out of fishing mode: weapons back on, or the pole put away.
function ns.ExitFishing()
  if not ns.PoleEquipped() then return end
  if not ns.SwapBack("exit") then ns.StowPole() end
end

---------------------------------------------------------------------------
-- Lures
---------------------------------------------------------------------------

-- Seconds left on the lure (temporary enchant) on your main hand, or nil.
function ns.LureTimeLeft()
  if C_PaperDollInfo and C_PaperDollInfo.GetTemporaryEnchantmentInfo then
    local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(SLOT_MH)
    if not info then return nil end
    local ms = info.remainingTimeMs
    if IsSecret(ms) then return 1 end
    return (ms or 0) / 1000
  end
  if GetWeaponEnchantInfo then
    local has, ms = GetWeaponEnchantInfo()
    if has then return (ms or 0) / 1000 end
  end
  return nil
end

-- With the pole in hand: "on", "reapply" (your lure wore off and you have
-- more of it), "none" (no lure on, nothing to top up), or nil.
function ns.LureState()
  if not ns.db.lure or not ns.PoleEquipped() then return nil end
  if ns.LureTimeLeft() then return "on" end
  if st.lureSeen and ns.cdb.lure and InBags(ns.cdb.lure) then return "reapply" end
  return "none"
end

-- Use-spell of each item seen in your bags while fishing, so the item behind a
-- spell can be found even after you used up the last one.
local itemBySpell, spellChecked = {}, {}
local function NoteBagItemSpells()
  EachBagItem(function(id)
    if not spellChecked[id] then
      local _, spellID = GetItemSpell(id)
      if spellID then
        itemBySpell[spellID] = id
        spellChecked[id] = true
      end
    end
  end)
end
ns.NoteBagItemSpells = NoteBagItemSpells

-- You just used an item with the pole in hand. If a fresh lure shows up on the
-- pole a moment later, that item is your lure.
local function LearnLure(spellID)
  local lure = itemBySpell[spellID]
  if not lure then
    NoteBagItemSpells()
    lure = itemBySpell[spellID]
  end
  if not lure then return end
  local before = math.min(ns.LureTimeLeft() or 0, st.lureLeftAtTick or 0)
  C_Timer.After(1, function()
    local after = ns.LureTimeLeft()
    if not after or after <= before + 5 or not ns.PoleEquipped() then return end
    if ns.cdb.lure ~= lure then
      Print("Got it: when your %s wears off, a tap of Interact puts on another.", ns.ItemName(lure))
    end
    ns.cdb.lure = lure
    st.lureSeen, st.lureWasOn = true, true
    ns.Evaluate()
  end)
end

local function CarryingALure()
  if ns.cdb.lure and InBags(ns.cdb.lure) then return ns.cdb.lure end
  for id in pairs(KNOWN_LURES) do
    if InBags(id) then return id end
  end
end

local function WarnNoLure()
  if not ns.db.lure or st.lureWarned or ns.LureState() ~= "none" then return end
  st.lureWarned = true
  local remembered, carried = ns.cdb.lure, CarryingALure()
  if remembered and not InBags(remembered) then
    Print("Fishing without a lure: you're out of %s.", ns.ItemName(remembered))
  elseif carried then
    Print("Fishing without a lure. You have %s; put one on and I'll keep it topped up.", ns.ItemName(carried))
  else
    Print("Fishing without a lure.")
  end
end

local function LureTick()
  if not ns.PoleEquipped() then
    st.lureWasOn, st.lureLeftAtTick = false, 0
  else
    local left = ns.LureTimeLeft()
    if left and ns.cdb.lure then st.lureSeen = true end
    if st.lureWasOn and not left and ns.db.lure and ns.cdb.lure then
      if InBags(ns.cdb.lure) then
        Print("Your %s wore off. Tap Interact to put on another (%d left).",
          ns.ItemName(ns.cdb.lure), GetItemCount(ns.cdb.lure))
      else
        Print("Your %s wore off, and you're out of them.", ns.ItemName(ns.cdb.lure))
      end
    end
    st.lureWasOn, st.lureLeftAtTick = left ~= nil, left or 0
  end
  local state = ns.LureState()
  if state ~= st.lureState then
    st.lureState = state
    ns.Marker.Update()
  end
end

---------------------------------------------------------------------------
-- Bobber assist: stretch the Interact key's reach while the bobber is out
---------------------------------------------------------------------------

function ns.BobberAssistOn()
  if not ns.db.bobberAssist or ns.cdb.cvarBackup then return end
  local backup
  for name, want in pairs(BOBBER_CVARS) do
    local current = tonumber(GetCVar(name))
    if current and current < want and pcall(SetCVar, name, tostring(want)) then
      backup = backup or {}
      backup[name] = current
    end
  end
  ns.cdb.cvarBackup = backup
end

-- Also runs at login, in case a reload or crash left the settings stretched.
function ns.BobberAssistOff()
  local backup = ns.cdb and ns.cdb.cvarBackup
  if not backup then return end
  for name, value in pairs(backup) do pcall(SetCVar, name, tostring(value)) end
  ns.cdb.cvarBackup = nil
end

---------------------------------------------------------------------------
-- The Interact key: tap
---------------------------------------------------------------------------

local binder = CreateFrame("Frame")  -- owns the override bindings, and listens for events

-- A secure button the Interact key is pointed at while a tap should cast.
-- It acts when the key is let go, so a long press can become something else.
local castButton = CreateFrame("Button", CAST_BUTTON, UIParent, "SecureActionButtonTemplate")
local castButtonReady = false
local function SetUpCastButton()
  if castButtonReady or InCombatLockdown() then return end  -- (a /reload mid-fight finishes this later)
  castButton:SetSize(1, 1)
  castButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
  castButton:RegisterForClicks("AnyDown", "AnyUp")
  castButton:SetAttribute("useOnKeyDown", false)
  castButton:SetAttribute("type", "spell")
  castButtonReady = true
end
SetUpCastButton()

-- Decide, as the key comes up, what this tap does: put your lure back on,
-- cast, or nothing at all (it was a long press).
function ns.PrepareCastButton(button)
  local held = st.pressStart and (GetTime() - st.pressStart)
  st.pressStart = nil
  local longPress = st.suppressRelease or (ns.db.autoEquip and held and held > TAP_MAX)
  st.suppressRelease = false
  if longPress or DialogOpen() then
    button:SetAttribute("type", nil)
    return
  end
  local bag, slot
  if ns.LureState() == "reapply" then bag, slot = FindInBags(ns.cdb.lure) end
  if bag then
    button:SetAttribute("type", "item")
    button:SetAttribute("item", bag .. " " .. slot)
    button:SetAttribute("target-slot", SLOT_MH)  -- the lure goes on the pole
  else
    button:SetAttribute("type", "spell")
    button:SetAttribute("spell", ns.FishingName())
    button:SetAttribute("item", nil)
    button:SetAttribute("target-slot", nil)
  end
end

castButton:SetScript("PreClick", function(self, _, down)
  if InCombatLockdown() then return end
  if down then  -- nothing happens on the way down; just note the time
    st.pressStart = GetTime()
    st.suppressRelease = false
    return
  end
  ns.PrepareCastButton(self)
end)

local function DesiredMode()
  if not ns.db.enabled or InCombatLockdown() then return nil end
  if not st.knowsFishing or st.channeling or Busy() or Moving() then return nil end
  if ns.SomethingToInteract() then return nil end
  if ns.PoleEquipped() then return "cast" end
  return nil
end

function ns.ApplyMode(mode)
  if InCombatLockdown() then return end
  SetUpCastButton()
  local keys = ns.InteractKeys()
  st.keys = keys
  if mode == "cast" and not ns.FishingName() then mode = nil end
  if #keys == 0 then mode = nil end
  local sig = (mode or "none") .. ":" .. table.concat(keys, ",")
  st.mode = mode
  if sig == st.applied then return end
  -- Record first: changing bindings can fire UPDATE_BINDINGS straight back at us.
  st.applied = sig
  st.applying = true
  ClearOverrideBindings(binder)
  if mode == "cast" then
    for _, key in ipairs(keys) do
      SetOverrideBindingClick(binder, true, key, CAST_BUTTON, "LeftButton")
    end
  end
  st.applying = false
end

function ns.ReleaseKey()
  st.applied, st.mode = nil, nil
  st.applying = true
  ClearOverrideBindings(binder)
  st.applying = false
end

---------------------------------------------------------------------------
-- The Interact key: long press
---------------------------------------------------------------------------

local MODIFIERS = { ALT = "IsAltKeyDown", CTRL = "IsControlKeyDown", SHIFT = "IsShiftKeyDown", META = "IsMetaKeyDown" }

-- Is this binding ("E", "SHIFT-F", "BUTTON4") being held, modifiers and all?
local function BindingHeld(binding)
  local key = (binding:sub(-1) == "-") and "-" or binding:match("([^%-]+)$")
  if not key or not IsKeyDown(key) then return false end
  for mod, fnName in pairs(MODIFIERS) do
    local isDown = _G[fnName] ~= nil and _G[fnName]() == true
    local wanted = binding:find(mod .. "-", 1, true) ~= nil
    if isDown ~= wanted then return false end
  end
  return true
end

-- What a long press started right now would do.
function ns.HoldKind()
  if not ns.db.autoEquip or Busy() then return nil end
  if ns.PoleEquipped() then
    -- While fishing (a press that hooks the bobber counts) or with nothing else around.
    local justFished = GetTime() - st.channelEndedAt < 0.5
    if st.channeling or justFished or not ns.SomethingToInteract() then return "exit" end
  elseif st.pole and not ns.SomethingToInteract() then
    return "equip"
  end
  return nil
end

function ns.HoldShowing()
  local h = st.hold
  return h.active and h.shown and not h.fired and h.kind ~= nil
end

function ns.ResetHold()
  local h = st.hold
  local wasShowing = ns.HoldShowing()
  h.active, h.fired, h.shown, h.kind = false, false, false, nil
  if wasShowing then ns.Marker.Update() end
end

local function OnLongPress(kind)
  if InCombatLockdown() then return end
  if kind == "equip" and not ns.PoleEquipped() then
    ns.EquipPole()
  elseif kind == "exit" and ns.PoleEquipped() then
    ns.ExitFishing()
  end
end

-- Watches the Interact key while a long press could mean something.
local poller = CreateFrame("Frame")
poller:Hide()
poller:SetScript("OnUpdate", function()
  local h = st.hold
  local down = false
  if not (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()) then
    for _, key in ipairs(st.keys) do
      if BindingHeld(key) then down = true break end
    end
  end
  if not down then
    if h.active then ns.ResetHold() end
    return
  end
  local now = GetTime()
  if not h.active then
    h.active, h.start, h.fired, h.shown = true, now, false, false
    h.kind = ns.HoldKind()
    return
  end
  if not h.kind or h.fired then return end
  local held = now - h.start
  if held >= ns.db.holdSeconds then
    h.fired = true
    st.suppressRelease = true
    OnLongPress(h.kind)
    ns.Marker.Update()
  elseif not h.shown and held >= HOLD_SHOW_AFTER then
    h.shown = true
    ns.Marker.Update()
  end
end)

local function UpdatePoller()
  local possible = ns.db.enabled and ns.db.autoEquip and st.knowsFishing and not st.combat and not DialogOpen()
    and #st.keys > 0 and (st.pole ~= nil or ns.PoleEquipped())
  if possible then
    poller:Show()
  else
    poller:Hide()
    ns.ResetHold()
  end
end

---------------------------------------------------------------------------
-- Putting it together
---------------------------------------------------------------------------

function ns.Evaluate()
  if not ns.db or InCombatLockdown() then return end
  ns.ApplyMode(DesiredMode())
  UpdatePoller()
  ns.Marker.Update()
end

local function LeaveTick()
  if not ns.db.swapBack or st.channeling or not ns.PoleEquipped() then return end
  if GetTime() < st.nextSwapTry then return end
  local leaving
  if IsMounted() or UnitOnTaxi("player") then
    leaving = "mount"
  else
    local here = ns.Position()
    if here then
      if not st.anchor then
        st.anchor = here
      elseif here.instance ~= st.anchor.instance then
        leaving = "zone"
      else
        local dx, dy = here.x - st.anchor.x, here.y - st.anchor.y
        if dx * dx + dy * dy > LEAVE_YARDS * LEAVE_YARDS then leaving = "walked" end
      end
    elseif st.movingSince and GetTime() - st.movingSince > LEAVE_MOVING_SECONDS then
      leaving = "walked"
    end
  end
  if leaving then
    st.nextSwapTry = GetTime() + 3
    ns.SwapBack(leaving)
  end
end

local function Tick()
  if not ns.db or not ns.db.enabled or InCombatLockdown() then return end
  LureTick()
  LeaveTick()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = {}

-- Interact belongs to the dialog (including QuickTurnIn) even after a target change.
-- Track both because gossip can close after the first quest event.
function events.GOSSIP_SHOW() st.gossipOpen = true; ns.Evaluate() end
function events.GOSSIP_CLOSED() st.gossipOpen = false; ns.Evaluate() end
function events.QUEST_GREETING() st.questOpen = true; ns.Evaluate() end
events.QUEST_DETAIL = events.QUEST_GREETING
events.QUEST_PROGRESS = events.QUEST_GREETING
events.QUEST_COMPLETE = events.QUEST_GREETING
function events.QUEST_FINISHED() st.questOpen = false; ns.Evaluate() end

local function CheckSetup()
  if not st.knowsFishing then return end
  if #ns.InteractKeys() == 0 then
    Print("Your Interact key isn't bound. Set \"Interact With Target\" under Options > Keybindings.")
    return
  end
  local flags = tonumber(GetCVar("SoftTargetInteract")) or 0
  if flags == 0 or (flags == 1 and not GetCVarBool("GamePadEnable")) then
    Print("Turn on Options > Controls > Enable Interact Key (or type /fal interact) so the key can hook your bobber.")
  end
end

function events.PLAYER_LOGIN()
  FishALilDB = FishALilDB or {}
  FishALilCharDB = FishALilCharDB or {}
  for k, v in pairs(DEFAULTS) do
    if FishALilDB[k] == nil then FishALilDB[k] = v end
  end
  ns.db, ns.cdb = FishALilDB, FishALilCharDB
  ns.BobberAssistOff()
  ns.Marker.Create()
  st.knowsFishing = ns.KnowsFishing()
  st.pole = ns.FindPole()
  if not ns.PoleEquipped() then ns.SnapshotWeapons() end
  C_Timer.NewTicker(0.5, Tick)
end

local setupChecked = false
function events.PLAYER_ENTERING_WORLD()
  st.gossipOpen, st.questOpen = false, false
  -- Spells and items can still be loading right at login.
  C_Timer.After(1, function()
    st.knowsFishing = ns.KnowsFishing()
    st.pole = ns.FindPole()
    if not setupChecked then
      setupChecked = true
      CheckSetup()
    end
    ns.Evaluate()
  end)
  ns.Evaluate()
end

function events.SPELLS_CHANGED()
  st.knowsFishing = ns.KnowsFishing()
  ns.Evaluate()
end

function events.BAG_UPDATE_DELAYED()
  st.pole = ns.FindPole()
  if ns.PoleEquipped() then NoteBagItemSpells() end
  ns.Evaluate()
end

function events.PLAYER_EQUIPMENT_CHANGED(slot)
  if slot ~= SLOT_MH and slot ~= SLOT_OH then return end
  if ns.PoleEquipped() then
    ns.cdb.pole = GetInventoryItemID("player", SLOT_MH)
    st.anchor = st.anchor or ns.Position()
    NoteBagItemSpells()
  else
    st.anchor = nil
    st.lureWarned = false  -- a new fishing session gets its own heads-up
    st.snapGen = st.snapGen + 1
    local gen = st.snapGen
    C_Timer.After(SNAPSHOT_DELAY, function()
      if st.snapGen == gen and GetTime() >= st.quietSnapUntil then ns.SnapshotWeapons() end
    end)
  end
  st.pole = ns.FindPole()
  ns.Evaluate()
end

function events.PLAYER_STARTED_MOVING()
  st.movingSince = GetTime()
  ns.Evaluate()
end

function events.PLAYER_STOPPED_MOVING()
  st.movingSince = nil
  ns.Evaluate()
  C_Timer.After(0.1, ns.Evaluate)  -- speed can lag the event by a frame
end

function events.UNIT_SPELLCAST_CHANNEL_START(unit, _, spellID)
  if unit ~= "player" or not ns.IsFishingSpell(spellID) then return end
  st.channeling = true
  st.anchor = ns.Position() or st.anchor
  ns.BobberAssistOn()
  WarnNoLure()
  ns.Evaluate()
end

function events.UNIT_SPELLCAST_CHANNEL_STOP(unit)
  if unit ~= "player" or not st.channeling then return end
  st.channeling = false
  st.channelEndedAt = GetTime()
  ns.BobberAssistOff()
  ns.Evaluate()
end

function events.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
  if unit ~= "player" or not spellID or IsSecret(spellID) or ns.IsFishingSpell(spellID) then return end
  if InCombatLockdown() or not ns.PoleEquipped() then return end
  LearnLure(spellID)
end

function events.PLAYER_REGEN_DISABLED()
  -- The last moment before combat lockdown: let go of the key, put things back.
  st.combat = true
  ns.ReleaseKey()
  UpdatePoller()
  ns.BobberAssistOff()
  if ns.db.enabled and ns.db.swapBack then ns.SwapBack("combat") end
  ns.Marker.Update()
end

function events.PLAYER_REGEN_ENABLED()
  st.combat = false
  ns.Evaluate()
end
function events.PLAYER_SOFT_INTERACT_CHANGED() ns.Evaluate() end
function events.PLAYER_TARGET_CHANGED() ns.Evaluate() end
function events.PLAYER_MOUNT_DISPLAY_CHANGED() ns.Evaluate() end
function events.UPDATE_BINDINGS()
  if not st.applying then ns.Evaluate() end
end
function events.PLAYER_DEAD() ns.Evaluate() end
function events.PLAYER_ALIVE() ns.Evaluate() end
function events.PLAYER_UNGHOST() ns.Evaluate() end

function events.UI_ERROR_MESSAGE(_, message)
  if message and not IsSecret(message) and SPELL_FAILED_NOT_FISHABLE and message == SPELL_FAILED_NOT_FISHABLE then
    ns.Marker.Flash()
  end
end

function events.PLAYER_LOGOUT()
  ns.BobberAssistOff()
end

binder:SetScript("OnEvent", function(_, event, ...)
  if not ns.db and event ~= "PLAYER_LOGIN" then return end  -- saved settings not loaded yet
  local handler = events[event]
  if handler then handler(...) end
end)

for event in pairs(events) do
  if event:find("^UNIT_") then
    pcall(binder.RegisterUnitEvent, binder, event, "player")
  else
    pcall(binder.RegisterEvent, binder, event)
  end
end

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------

local TOGGLES = {
  { cmd = "equip", key = "autoEquip", label = "hold Interact to put your pole on and off" },
  { cmd = "swap", key = "swapBack", label = "weapons back on when you leave, mount or fight" },
  { cmd = "lure", key = "lure", label = "top up your lure when it wears off, warn when there's none" },
  { cmd = "marker", key = "marker", label = "on-screen fishing marker" },
  { cmd = "assist", key = "bobberAssist", label = "longer Interact reach while the bobber is out" },
}

local function OnOff(v) return v and "|cff40ff40on|r" or "|cffff6060off|r" end

local function Status()
  local keys = ns.InteractKeys()
  Print("%s. Interact key: %s (hold %.1fs).", ns.db.enabled and "On" or "Off",
    #keys > 0 and table.concat(keys, " / ") or "|cffff6060not bound|r", ns.db.holdSeconds)
  local pole
  if ns.PoleEquipped() then
    pole = ns.ItemName(GetInventoryItemID("player", SLOT_MH)) .. " (in hand)"
  elseif st.pole then
    pole = ns.ItemName(st.pole) .. " (in your bags)"
  else
    pole = "none found"
  end
  local w, names = ns.cdb.weapons, {}
  if w and w.mh then names[#names + 1] = ns.ItemName(w.mh) end
  if w and w.oh then names[#names + 1] = ns.ItemName(w.oh) end
  local weapons = #names > 0 and table.concat(names, " + ") or "none remembered yet"
  local lure = ns.cdb.lure and (ns.ItemName(ns.cdb.lure) .. " (" .. GetItemCount(ns.cdb.lure) .. " left)")
    or "none learned yet"
  Print("  Pole: %s. Weapons to put back: %s. Lure: %s.", pole, weapons, lure)
  for _, t in ipairs(TOGGLES) do
    Print("  /fal %s [%s] %s", t.cmd, OnOff(ns.db[t.key]), t.label)
  end
  Print("  /fal on | off | hold <seconds> | move | reset | back | interact")
end

SLASH_FISHALIL1 = "/fal"
SLASH_FISHALIL2 = "/fishalil"
SlashCmdList.FISHALIL = function(msg)
  local cmd, arg = strtrim((msg or ""):lower()):match("^(%S*)%s*(.-)$")
  if cmd == "on" or cmd == "off" then
    ns.db.enabled = (cmd == "on")
    Print(ns.db.enabled and "On." or "Off. Your Interact key is back to normal.")
    if InCombatLockdown() then Print("Takes effect after combat.") end
    ns.Evaluate()
    return
  end
  for _, t in ipairs(TOGGLES) do
    if cmd == t.cmd then
      ns.db[t.key] = not ns.db[t.key]
      Print("%s: %s.", (t.label:gsub("^%l", string.upper)), OnOff(ns.db[t.key]))
      if t.key == "bobberAssist" and not ns.db.bobberAssist then ns.BobberAssistOff() end
      ns.Evaluate()
      return
    end
  end
  if cmd == "hold" then
    local seconds = tonumber(arg)
    if seconds then
      ns.db.holdSeconds = math.max(0.8, math.min(3, seconds))
    end
    Print("Long press: %.1f seconds. (/fal hold 1.2 to change it)", ns.db.holdSeconds)
  elseif cmd == "move" then
    local unlocked = ns.Marker.ToggleMove()
    Print(unlocked and "Drag the marker where your casts land. /fal move again to lock it."
      or "Marker locked.")
  elseif cmd == "reset" then
    ns.Marker.ResetPosition()
    Print("Marker back to its default spot.")
  elseif cmd == "back" then
    if InCombatLockdown() then
      Print("Can't swap weapons in combat.")
    elseif not ns.PoleEquipped() then
      Print("You're not holding a fishing pole.")
    else
      ns.ExitFishing()
    end
  elseif cmd == "interact" then
    if InCombatLockdown() then
      Print("Try again after combat.")
    else
      SetCVar("SoftTargetInteract", "3")
      Print("Interact Key turned on.")
      ns.Evaluate()
    end
  else
    Status()
  end
end
