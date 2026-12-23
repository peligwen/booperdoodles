-- Consumeration: status, Food and all applicable assigned slots, anchored on the left.
--
-- Each icon's border: red = missing, orange = low, yellow = early warning or pending,
-- blue = potion ready. Top left: stock. Bottom right: time remaining. The status
-- icon: a green check when everything's up, a red cross when something's missing, a yellow "?" when
-- something's running out or on its way, the Consumeration icon while nothing's in your slots;
-- crossed swords in combat. Under it, your consume-next key.
-- In combat the icons can't come and go, so the bar stays as it was when the fight started.
--
-- The mouse works as it does on action bars and bags:
--   Click an icon: use that slot's item on its own, now (not while its buff is up with time to spare:
--     ctrl-click for that). Shift-click while typing in chat: link it.
--   Click the status icon (or press your key): consume the next one, left to right, one per press
--     (then a second's pause, shown as a sweep on the status icon). Never a potion: click a potion's
--     icon to drink that one, so pressing your key again and again can't waste one.
--   Right-click an icon: pick its item from your bags. Right-click the status icon or the bar's
--     edge: slots and settings.
--   Shift-drag an icon onto another: change the order. Shift-drag the status icon (or the bar's
--     edge): move the bar (unless /cons lock).
--   Hover for details.
--
-- The icons are secure and can't be changed in combat, so as a fight starts they are set up for it:
-- a click on an icon uses its item (a potion's icon drinks it); your key and the status icon do
-- nothing until the fight is over.
-- The bar can't be moved or resized in combat; the icons keep counting from the last reading.

local _, ns = ...
local C = ns.C
local HUGE = C.HUGE

local GREEN, RED, YELLOW, GRAY = { 0.15, 0.8, 0.15 }, { 1, 0.2, 0.2 }, { 1, 210/255, 0 }, { 0.35, 0.35, 0.35 }
local ORANGE = { 1, 128/255, 0 }
local BLUE = { 0.2, 0.5, 0.95 }
local STATUS_COLORS = { up = GREEN, missing = RED, soon = YELLOW, low = ORANGE, pending = YELLOW, na = GRAY, ready = BLUE, cooldown = GRAY }
-- Across the bar: padding, the status icon, a gap, the slot icons (with a little space between),
-- padding. Up and down: padding, an icon, padding.
local PAD, STATUS, GAP, ICON, STEP = 5, 18, 4, 28, 30
local READY_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
local WAIT_ICON = "Interface\\RaidFrame\\ReadyCheck-Waiting"
local NOTREADY_ICON = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local COMBAT_ICON = "Interface\\Icons\\Ability_DualWield" -- crossed swords
local LOGO_ICON = "Interface\\AddOns\\Consumeration\\Media\\Logo" -- nothing in your slots yet

local function BarWidth(n)
	return PAD + STATUS + ((n > 0) and (GAP + n * STEP - (STEP - ICON)) or 0) + PAD
end

-- Created when the file loads so the key binding always has a button to click. The bar itself
-- (its edge) takes the shift-drag and the right-click.
local hud = CreateFrame("Frame", "ConsumerationHUD", UIParent, "BackdropTemplate")
hud:SetSize(BarWidth(0), PAD * 2 + ICON)
hud:SetMovable(true)
hud:SetClampedToScreen(true)
hud:Hide()
hud:SetBackdrop({
	bgFile = "Interface\\Buttons\\WHITE8X8",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	edgeSize = 12,
	insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
hud:SetBackdropColor(0, 0, 0, 0.6)
hud:SetBackdropBorderColor(0.5, 0.5, 0.5, 0.9)
hud:EnableMouse(true)
hud:RegisterForDrag("LeftButton")

-- What your key binding clicks: always there, off screen.
local keyButton = CreateFrame("Button", "ConsumerationKeyButton", UIParent, "SecureActionButtonTemplate")

-- The status icon (click: consume next, like your key).
local button = CreateFrame("Button", "ConsumerationButton", hud, "SecureActionButtonTemplate")
C.button = button

local icon = button:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints()
icon:SetTexture(WAIT_ICON)
button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

-- Your consume-next key, under the status icon, as action bars show theirs.
local hotkey = hud:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
hotkey:SetPoint("TOP", button, "BOTTOM", 0, 1)
hotkey:SetWidth(STATUS + GAP + PAD)
hotkey:SetJustifyH("CENTER")
hotkey:SetWordWrap(false)

local function SetStatus(tex)
	icon:SetTexture(tex)
	if tex == COMBAT_ICON then
		icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	else
		icon:SetTexCoord(0, 1, 0, 1)
	end
end

-- The pause after each press of your key, swept over the status icon as action buttons show a cooldown.
local keyCooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
keyCooldown:SetAllPoints()
if keyCooldown.SetDrawEdge then keyCooldown:SetDrawEdge(false) end
if keyCooldown.SetHideCountdownNumbers then keyCooldown:SetHideCountdownNumbers(true) end
C.keyCooldown = keyCooldown

local glow = button:CreateTexture(nil, "OVERLAY")
glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
glow:SetBlendMode("ADD")
glow:SetPoint("CENTER")
glow:SetSize(STATUS * 1.9, STATUS * 1.9)
glow:SetAlpha(0)
local pulse = glow:CreateAnimationGroup()
pulse:SetLooping("BOUNCE")
local fade = pulse:CreateAnimation("Alpha")
fade:SetFromAlpha(0)
fade:SetToAlpha(1)
fade:SetDuration(0.35)

---------------------------------------------------------------------------
-- Moving: shift-drag the status icon or the bar's edge (unless locked). Shift, as on locked action
-- bars, so a click that wobbles never moves anything.
---------------------------------------------------------------------------
local dragging, dragEnded = false, 0

local function StartDrag()
	if C.db and not C.db.locked and IsShiftKeyDown() and not InCombatLockdown() then
		dragging = true
		hud:StartMoving()
	end
end

-- Pins the bar by its top left corner where it is now, so it grows and shrinks to the right.
local function PinLeft()
	local left, top = hud:GetLeft(), hud:GetTop()
	if not (C.db and type(left) == "number" and type(top) == "number") or InCombatLockdown() then return false end
	hud:ClearAllPoints()
	hud:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	C.db.point, C.db.relPoint, C.db.x, C.db.y = "TOPLEFT", "BOTTOMLEFT", left, top
	return true
end

local function StopDrag()
	if not dragging then return end
	dragging, dragEnded = false, GetTime()
	hud:StopMovingOrSizing()
	if not PinLeft() then
		local point, _, relPoint, x, y = hud:GetPoint(1)
		if C.db and point then C.db.point, C.db.relPoint, C.db.x, C.db.y = point, relPoint, x, y end
	end
end

-- A click that ends a drag isn't a click.
local function JustDragged() return dragging or GetTime() - dragEnded < 0.3 end
C.JustDragged = JustDragged

---------------------------------------------------------------------------
-- Rearranging: drag a slot (shift-drag an icon on the bar, drag a square in the window) onto another. A copy of
-- its icon follows the cursor; a yellow line shows which side of the other it lands on.
---------------------------------------------------------------------------
local ghost = CreateFrame("Frame", nil, UIParent)
ghost:SetFrameStrata("TOOLTIP")
ghost:SetSize(ICON, ICON)
ghost:SetAlpha(0.75)
ghost.tex = ghost:CreateTexture(nil, "ARTWORK")
ghost.tex:SetAllPoints()
ghost.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
ghost:Hide()
local marker = CreateFrame("Frame", nil, UIParent)
marker:SetFrameStrata("TOOLTIP")
marker.tex = marker:CreateTexture(nil, "OVERLAY")
marker.tex:SetAllPoints()
marker.tex:SetColorTexture(1, 0.82, 0, 1)
marker:Hide()

local slotDrag -- { key, list = function() -> { { frame, key }... } in order, across = a row (else a column), shown }

-- The slot under the cursor, its place, and the dragged one's place.
local function DropTarget(d)
	local hit, hitAt, fromAt
	for i, t in ipairs(d.list()) do
		if t.key == d.key then fromAt = i end
		if t.frame:IsVisible() and t.frame:IsMouseOver() then hit, hitAt = t, i end
	end
	return hit, hitAt, fromAt
end

ghost:SetScript("OnUpdate", function(self)
	local d = slotDrag
	if not d then
		self:Hide()
		marker:Hide()
		return
	end
	local x, y = GetCursorPosition()
	local scale = UIParent:GetEffectiveScale()
	self:ClearAllPoints()
	self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
	local hit, hitAt, fromAt = DropTarget(d)
	if not (hit and fromAt and hit.key ~= d.key) then
		marker:Hide()
		return
	end
	local f, later = hit.frame, hitAt > fromAt -- moving right (down) lands after it, left (up) before it
	marker:ClearAllPoints()
	if d.across and later then
		marker:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, 2)
		marker:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 2, -2)
	elseif d.across then
		marker:SetPoint("TOPRIGHT", f, "TOPLEFT", 0, 2)
		marker:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -2, -2)
	elseif later then
		marker:SetPoint("TOPLEFT", f, "BOTTOMLEFT", -2, 1)
		marker:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 2, -1)
	else
		marker:SetPoint("BOTTOMLEFT", f, "TOPLEFT", -2, -1)
		marker:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 1)
	end
	marker:Show()
end)

function C:StartSlotDrag(key, tex, list, across, shown)
	if InCombatLockdown() then
		self:Say("order", "Can't rearrange the bar in combat.")
		return
	end
	slotDrag = { key = key, list = list, across = across, shown = shown }
	ghost.tex:SetTexture(tex)
	ghost:Show()
	dragging = true
	GameTooltip:Hide()
end

function C:StopSlotDrag()
	local d = slotDrag
	if not d then return end
	slotDrag = nil
	ghost:Hide()
	marker:Hide()
	dragging, dragEnded = false, GetTime()
	local hit = DropTarget(d)
	if hit and hit.key ~= d.key and self:MoveSlot(d.key, hit.key, d.shown and d.shown()) then
		pcall(self.Evaluate, self)
		self:RefreshWindow()
	end
end

hud:SetScript("OnDragStart", StartDrag)
hud:SetScript("OnDragStop", StopDrag)
hud:SetScript("OnMouseUp", function(_, mouse)
	if mouse == "RightButton" then C:ToggleWindow() end
end)

---------------------------------------------------------------------------
-- The slot icons
---------------------------------------------------------------------------
local function HideTip() GameTooltip:Hide() end

-- The long version of a slot's state, for tooltips.
local function PotionLong(st)
	if st.status == "na" then
		return "Empty: right-click to pick a potion for it.", 0.7, 0.7, 0.7
	end
	if st.status == "up" then
		return "Up" .. ((st.left and st.left < HUGE) and (": " .. C.FmtLong(st.left) .. " left") or ""), 0.2, 1, 0.2
	end
	if st.status == "pending" then return "On its way...", 1, 0.82, 0 end
	if st.out then return "None left in your bags.", 1, 0.25, 0.25 end
	if st.status == "cooldown" then return "On cooldown: " .. C.FmtLong(st.cd) .. ".", 0.7, 0.7, 0.7 end
	return "Ready. Click it to drink it, in combat too (your key never does).", 0.3, 0.65, 1
end

local function StateLong(st)
	if not st then return "Not on the bar right now.", 0.7, 0.7, 0.7 end
	if st.def.cat == "potion" then return PotionLong(st) end
	if st.status == "na" then
		if st.why == "nothing in this slot" then
			return "Empty: right-click to pick an item for it.", 0.7, 0.7, 0.7
		end
		return "Nothing to do: " .. (st.why or "") .. ".", 0.7, 0.7, 0.7
	end
	local left = st.left and st.left < HUGE and (C.FmtLong(st.left) .. " left") or nil
	if st.stage == "unknown" then return "Active, timer unavailable.", 0.7, 0.7, 0.7 end
	if st.stage == "soon" or st.stage == "low" then
		local color = STATUS_COLORS[st.stage]
		local hint = st.status == "soon" and " Refresh due." or ""
		return C.FmtLong(math.ceil(st.left)) .. " left." .. hint, color[1], color[2], color[3]
	end
	if st.status == "up" or st.status == "soon" then
		return "Up" .. (left and (": " .. left) or "") .. (st.status == "soon" and ". Refresh due." or ""), 0.2, 1, 0.2
	end
	if st.status == "pending" then return "On its way...", 1, 0.82, 0 end
	if st.out then return "Missing, and none left in your bags.", 1, 0.25, 0.25 end
	return "Missing.", 1, 0.25, 0.25
end

local function PipOnEnter(self)
	local def = self.def
	local st = C:StateFor(def.key)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:AddLine(def.label)
	local slot = st and st.slot
	if slot and slot.item then
		GameTooltip:AddLine(C:SlotItemName(def.key), 1, 1, 1)
	end
	GameTooltip:AddLine(StateLong(st))
	if slot and slot.item then
		local buffs = C:SlotBuffText(def.key)
		if buffs then GameTooltip:AddLine("Counts as up with: " .. buffs, 0.8, 0.8, 0.8, true) end
		local knock = C:KnockNote(def.key)
		if knock then GameTooltip:AddLine(knock, 1, 0.6, 0.2, true) end
		if st.item then
			GameTooltip:AddLine(st.count .. " in your bags", 0.8, 0.8, 0.8)
		else
			GameTooltip:AddLine("None in your bags", 1, 0.3, 0.3)
		end
	end
	GameTooltip:AddLine(" ")
	if InCombatLockdown() then
		if self.armed then GameTooltip:AddLine("Click: use " .. C.ItemName(self.armed), 0.6, 0.8, 1) end
	else
		local ok, ust, _, upSt = pcall(C.SlotUse, C, def.key)
		if ok and ust then
			GameTooltip:AddLine("Click: use " .. C.ItemName(ust.item) .. " now", 0.6, 0.8, 1)
		elseif ok and upSt then
			GameTooltip:AddLine("Ctrl-click: use " .. C.ItemName(upSt.item) .. " anyway (it's up)", 0.6, 0.8, 1)
		end
	end
	GameTooltip:AddLine("Right-click: pick an item", 0.6, 0.8, 1)
	GameTooltip:AddLine("Shift-drag onto another icon: change the order", 0.6, 0.8, 1)
	GameTooltip:Show()
end

-- Each icon is a secure button of its own, so a click can use its item. Set up (size, clicks,
-- scripts) out of combat, with the status icon.
local pips = {}
for _, def in ipairs(C.SLOTS) do
	local p = CreateFrame("Button", nil, hud, "SecureActionButtonTemplate")
	p.bg = p:CreateTexture(nil, "BACKGROUND") -- the coloured border
	p.bg:SetAllPoints()
	p.bg:SetColorTexture(0.3, 0.3, 0.3, 1)
	p.icon = p:CreateTexture(nil, "ARTWORK")
	p.icon:SetPoint("TOPLEFT", 2, -2)
	p.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	p.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	p.text = p:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	p.text:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
	p.text:SetTextColor(1, 1, 1)
	p.text:SetPoint("BOTTOMRIGHT", -1, 2)
	p.tag = p:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall") -- how many you have
	p.tag:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
	p.tag:SetPoint("TOPLEFT", 2, -2)
	if def.key == "offhand" then
		p.oh = p:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
		p.oh:SetFont(STANDARD_TEXT_FONT, 8, "OUTLINE")
		p.oh:SetPoint("TOPRIGHT", -2, -2)
		p.oh:SetText("|cffffd200OH|r")
	end
	p.def = def
	if not InCombatLockdown() then p:Hide() end
	pips[def.key] = p
end

local WHITE = { 1, 1, 1 }
local function setPip(p, st)
	local def = p.def
	local status = st and (st.stage or st.status) or "na"
	local color = (st and st.out and def.cat == "potion") and RED or STATUS_COLORS[status] or GRAY
	p.bg:SetColorTexture(color[1], color[2], color[3], 1)
	local id = st and st.assigned and (st.item or st.slot.item)
	p.icon:SetTexture(id and C.ItemIcon(id) or def.icon)
	p.icon:SetDesaturated(status == "na" or status == "cooldown" or
		(st and st.out and (status == "missing" or def.cat == "potion")) or false)
	p.icon:SetAlpha(status == "na" and 0.45 or 1)
	local text = ""
	if def.cat ~= "potion" and st and st.left and st.left < HUGE then
		local seconds = math.ceil(st.left)
		text = C.FmtShort(seconds) .. (seconds < 60 and "s" or "")
	elseif status == "unknown" then
		text = "?"
	elseif status == "cooldown" then
		text = C.FmtShort(st.cd)
	elseif status == "up" and def.cat == "potion" and st.left and st.left < 600 then
		text = C.FmtShort(st.left)
	end
	p.text:SetText(text)
	local have = st and st.count or 0
	if not id then
		p.tag:SetText("")
	else
		local tint = have == 0 and RED or have <= 2 and ORANGE or have <= 5 and YELLOW or WHITE
		p.tag:SetTextColor(tint[1], tint[2], tint[3])
		p.tag:SetText(have > 99 and "99+" or tostring(have))
		if def.key == "offhand" and p.compactStock ~= (have > 99) then
			p.compactStock = have > 99
			p.tag:SetFont(STANDARD_TEXT_FONT, p.compactStock and 7 or 9, "OUTLINE")
		end
	end
end

---------------------------------------------------------------------------
-- Clicking. Each press comes as a "down" and an "up"; the button acts on the up, so what it does is
-- worked out then (which modifier is held, a fresh reading) and cleared right after. The attributes
-- carry "*" so they work whatever modifier is held (ctrl on an icon, any modifier your key binding
-- has); only the left button ever uses anything.
---------------------------------------------------------------------------
local function ClearAction(b)
	b:SetAttribute("*type1", nil)
	b:SetAttribute("*item1", nil)
	b:SetAttribute("*target-slot1", nil)
	b:SetAttribute("*macrotext1", nil)
	-- what 1.7 and earlier set as a fight started
	b:SetAttribute("shift-type1", nil)
	b:SetAttribute("shift-item1", nil)
	b:SetAttribute("shift-target-slot1", nil)
end

-- As a fight starts (the last moment the buttons may change): set a button to use a slot's item
-- for the whole fight, on any left-click. By name, so it finds the item wherever it sits in your
-- bags. Returns the item, or nil.
local function ArmItem(b, st)
	ClearAction(b)
	if not (st and st.assigned and st.item) or st.status == "na" then return nil end
	b:SetAttribute("*type1", "item")
	b:SetAttribute("*item1", C.ItemCached(st.item) and C.ItemName(st.item) or ("item:" .. st.item))
	if st.def.inv then b:SetAttribute("*target-slot1", st.def.inv) end
	return st.item
end

-- Sets a button up to use these (slot states) on this click. Returns the ones found in your bags.
function C:SetAction(b, list)
	local used, lines, single = {}, {}, nil
	for _, st in ipairs(list) do
		local bag, slot = self:FindInBags(st.item)
		if bag then
			used[#used + 1] = st
			lines[#lines + 1] = "/use " .. bag .. " " .. slot
			if st.def.inv then lines[#lines + 1] = "/use " .. st.def.inv end
			single = single or { bag = bag, slot = slot, st = st }
		end
	end
	if #used == 0 then return nil end
	if #used == 1 then
		b:SetAttribute("*type1", "item")
		b:SetAttribute("*item1", single.bag .. " " .. single.slot)
		if single.st.def.inv then b:SetAttribute("*target-slot1", single.st.def.inv) end
	else
		b:SetAttribute("*type1", "macro")
		b:SetAttribute("*macrotext1", table.concat(lines, "\n"))
	end
	return used
end

function C:SayNothing()
	if C.flag(UnitIsDeadOrGhost, false, "player") then
		return self:Say("nothing", "Can't use anything while you're dead.")
	end
	local out, pending, any, potOut = {}, 0, false, {}
	for _, st in ipairs(self.states) do
		if st.assigned then any = true end
		if st.def.cat == "potion" then
			-- not your key's: only said when there's nothing else to say
			if st.assigned and st.out then potOut[#potOut + 1] = self:SlotItemName(st.key) end
		else
			if st.out then out[#out + 1] = self:SlotItemName(st.key) end
			if st.status == "pending" then pending = pending + 1 end
		end
	end
	if #out > 0 then
		self:Say("nothing", "|cffff6060Out of %s.|r", table.concat(out, ", "))
	elseif pending > 0 then
		return -- already on its way
	elseif not any then
		self:Say("nothing", "Nothing in your slots yet: right-click an icon on the bar to pick its item.")
	elseif #potOut > 0 then
		self:Say("nothing", "|cff33ff33All consumed.|r |cffff6060Out of %s.|r", table.concat(potOut, ", "))
	else
		self:Say("nothing", "|cff33ff33All consumed.|r")
	end
end

-- A left-click on the status icon (any press of your key): consume next.
local function Consuming(self, mouse)
	if self == keyButton then return true end
	return mouse == "LeftButton" and not JustDragged()
end

local function PlanPreClick(self, mouse, down)
	if InCombatLockdown() then return end
	ClearAction(self)
	self.used, self.empty = nil, nil
	if down or not C.char or not Consuming(self, mouse) then return end
	local ok, err = pcall(C.Evaluate, C)
	if not ok then
		geterrorhandler()(err)
		return
	end
	local plan, why = C:Plan()
	if #plan > 0 then self.used = C:SetAction(self, plan) end
	if not self.used and not why then self.empty = true end -- (waiting a moment, or busy: quietly nothing)
end

local function PlanPostClick(self, mouse, down)
	if down then return end
	if mouse == "RightButton" then
		C:ToggleWindow()
		return
	end
	if InCombatLockdown() then
		if Consuming(self, mouse) and not C.toldCombat then
			C.toldCombat = true -- once a fight, however often the key is pressed
			if C.potionsArmed then
				C:Say("combat", "In combat: your key waits until the fight is over. To drink a potion, click its icon.")
			else
				C:Say("combat", "In combat: nothing can be used until the fight is over.")
			end
		end
		return
	end
	ClearAction(self)
	if self.used then
		C:MarkPending(self.used)
		local gap = C:KeyUsed(self.used)
		pcall(keyCooldown.SetCooldown, keyCooldown, GetTime(), gap)
	elseif self.empty then
		C:SayNothing()
	end
	self.used, self.empty = nil, nil
	C:MarkDirty()
	C_Timer.After(0.5, function() C:MarkDirty() end)
end

-- An icon. Click: use that slot's item on its own (a refresh before it runs out, the potion before
-- everything else is up), unless its buff is up with time to spare; ctrl-click: use it anyway.
-- Shift-click while typing in chat: link it. Right-click: pick its item. Shift-drag: the order.
local function BarTargets()
	local list = {}
	for _, d in ipairs(C:ActiveDefs()) do list[#list + 1] = { frame = pips[d.key], key = d.key } end
	return list
end

local function PipDragStart(self)
	if not IsShiftKeyDown() then return end -- a click that wobbled
	C:StartSlotDrag(self.def.key, self.icon:GetTexture(), BarTargets, true)
end

local function PipDragStop() C:StopSlotDrag() end

-- What the slot's item is (for a link), even when none are left in your bags.
local function PipItem(self)
	local st = C:StateFor(self.def.key)
	local slot = C.char and C.char.slots[self.def.key]
	return (st and st.item) or (slot and slot.item)
end

local function PipPreClick(self, mouse, down)
	if InCombatLockdown() then return end -- set up as the fight started
	ClearAction(self)
	self.used, self.why, self.link = nil, nil, nil
	if down or not C.char or mouse ~= "LeftButton" or JustDragged() then return end
	if C.LinkClick() and C.ChatBox() then
		self.link = true -- typing in chat: the link goes in, nothing is used
		return
	end
	local ok, err = pcall(C.Evaluate, C)
	if not ok then
		geterrorhandler()(err)
		return
	end
	local st, why = C:SlotUse(self.def.key, C.flag(IsControlKeyDown, false))
	if st then self.used = C:SetAction(self, { st }) end
	if not self.used then self.why = why or false end
end

local function PipPostClick(self, mouse, down)
	if down then return end
	if mouse == "RightButton" then
		C:OpenSlotMenu(self.def.key, self, true)
		return
	end
	if InCombatLockdown() then
		if mouse == "LeftButton" and not self.armed then
			C:Say("combat", "%s: nothing to use this fight (the slot was empty, or none in your bags, as it started).", self.def.label)
		end -- otherwise it went (or the game says why not)
		return
	end
	ClearAction(self)
	if self.link then
		C.LinkInChat(PipItem(self))
	elseif self.used then
		C:MarkPending(self.used)
	elseif self.why then
		C:Say("icon:" .. self.def.key, self.why)
	end -- nothing said: it's already on its way, or that was a drag
	self.used, self.why, self.link = nil, nil, nil
	C:MarkDirty()
	C_Timer.After(0.5, function() C:MarkDirty() end)
end

local function ButtonOnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine("Consumeration")
	if not C.char then
		GameTooltip:Show()
		return
	end
	local any = false
	for _, st in ipairs(C.states) do
		if st.assigned then any = true end
	end
	local key = C:KeyText()
	local press = "Click" .. (key and (" or " .. key) or "")
	if InCombatLockdown() then
		for _, st in ipairs(C.states) do
			if st.assigned and st.def.cat ~= "potion" and C:NeedsAttention(st) then
				GameTooltip:AddLine(st.def.label .. "  " .. C:StateText(st), 1, 1, 1)
			end
		end
		if C.potionsArmed then
			GameTooltip:AddLine("In combat: your key waits until the fight is over. Click a potion's icon to drink it.", 1, 1, 1, true)
		else
			GameTooltip:AddLine("In combat: nothing can be used until the fight is over.", 1, 1, 1, true)
		end
	else
		local queue = C:Queue()
		local _, why = C:Plan()
		local out = {}
		for i, st in ipairs(queue) do
			if i == 1 then
				GameTooltip:AddLine("Next: " .. C:SlotItemName(st.key, st.item), 1, 0.82, 0)
				if why == "busy" then GameTooltip:AddLine("once you're done casting or eating", 0.7, 0.7, 0.7) end
			else
				GameTooltip:AddLine("Then: " .. C:SlotItemName(st.key, st.item), 0.85, 0.85, 0.85)
			end
		end
		for _, st in ipairs(C.states) do
			if st.assigned and (st.status == "missing" or st.status == "soon") and not st.item then
				out[#out + 1] = C:SlotItemName(st.key)
			end
		end
		if #queue == 0 then
			if any then
				GameTooltip:AddLine("Nothing to use right now.", 0.2, 1, 0.2)
			else
				GameTooltip:AddLine("Nothing in your slots yet. Right-click to pick them.", 1, 1, 1, true)
			end
		end
		if #out > 0 then GameTooltip:AddLine("Out of: " .. table.concat(out, ", "), 1, 0.3, 0.3, true) end
		for _, st in ipairs(C.states) do
			if st.def.cat == "potion" and st.assigned then
				GameTooltip:AddLine("Potions: click one's icon to drink it (your key never does).", 0.85, 0.85, 0.85, true)
				break
			end
		end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(press .. ": consume the next one (one per press)", 0.6, 0.8, 1)
	GameTooltip:AddLine("Right-click: slots and settings", 0.6, 0.8, 1)
	if not C.db.locked then GameTooltip:AddLine("Shift-drag: move the bar", 0.6, 0.8, 1) end
	GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Setup and placing (out of combat; a /reload mid-fight finishes it afterwards)
---------------------------------------------------------------------------
local secureReady = false
local function SetupSecure()
	if secureReady then return true end
	if InCombatLockdown() then return false end
	keyButton:SetSize(1, 1)
	keyButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
	for _, b in ipairs({ keyButton, button }) do
		b:RegisterForClicks("AnyDown", "AnyUp")
		b:SetAttribute("useOnKeyDown", false)
		b:SetScript("PreClick", PlanPreClick)
		b:SetScript("PostClick", PlanPostClick)
	end
	button:SetSize(STATUS, STATUS)
	button:SetPoint("LEFT", hud, "LEFT", PAD, 0)
	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", StartDrag)
	button:SetScript("OnDragStop", StopDrag)
	button:SetScript("OnEnter", ButtonOnEnter)
	button:SetScript("OnLeave", HideTip)
	for _, p in pairs(pips) do
		p:SetSize(ICON, ICON)
		p:RegisterForClicks("AnyDown", "AnyUp")
		p:SetAttribute("useOnKeyDown", false)
		p:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		p:RegisterForDrag("LeftButton")
		p:SetScript("OnDragStart", PipDragStart)
		p:SetScript("OnDragStop", PipDragStop)
		p:SetScript("OnEnter", PipOnEnter)
		p:SetScript("OnLeave", HideTip)
		p:SetScript("PreClick", PipPreClick)
		p:SetScript("PostClick", PipPostClick)
	end
	secureReady = true
	return true
end

function C:PlaceHUD()
	if not SetupSecure() then
		self.pendingPlace = true -- the bar holds a secure button: move it after combat
		return
	end
	self.pendingPlace = nil
	local db = self.db
	hud:ClearAllPoints()
	hud:SetPoint(db.point or "CENTER", UIParent, db.relPoint or db.point or "CENTER", db.x or 0, db.y or -260)
	hud:SetScale(db.scale or 1)
	self:MarkDirty()
end

-- Which icons are out, how wide the bar is, whether it shows.
local laidOut
function C:LayoutHUD()
	if InCombatLockdown() or not SetupSecure() then
		self.pendingLayout = true -- the bar holds a secure button: resize it after combat
		return
	end
	self.pendingLayout = nil
	local defs = {}
	for _, d in ipairs(self:ActiveDefs()) do
		local st = self:StateFor(d.key)
		if d.key == "food" or (st and st.assigned and st.status ~= "na") then defs[#defs + 1] = d end
	end
	local keys = {}
	for i, d in ipairs(defs) do keys[i] = d.key end
	local sig = table.concat(keys, ",")
	if sig ~= laidOut then
		for _, p in pairs(pips) do
			p:Hide()
			p:ClearAllPoints()
		end
		local x = PAD + STATUS + GAP
		for _, d in ipairs(defs) do
			local p = pips[d.key]
			p:SetPoint("LEFT", hud, "LEFT", x, 0)
			p:Show()
			x = x + STEP
		end
		if self.db.point ~= "TOPLEFT" or self.db.relPoint ~= "BOTTOMLEFT" then PinLeft() end
		hud:SetWidth(BarWidth(#defs)) -- ends right after the last icon
		laidOut = sig
	end
	local want = self:InContext()
	if want ~= hud:IsShown() then hud:SetShown(want) end
end

function C:InitUI()
	self.uiReady = true
	self:PlaceHUD()
	self:LayoutHUD()
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
-- The status icon: in combat, crossed swords (a red cross once something should have run out);
-- otherwise the Consumeration icon while nothing's in your slots yet, a red cross when something's
-- missing, a yellow "?" while something's running out or on its way (or you're dead), and a green
-- check when everything's up.
function C:DrawHUD(inCombat)
	local any, missing, waiting, low = false, false, false, false
	for _, st in ipairs(self.states) do
		if st.assigned then any = true end
		if st.assigned and st.status == "missing" then missing = true end
		if st.status == "pending" or st.status == "soon" or (st.stage and st.stage ~= "up") then waiting = true end
		if st.assigned and st.stage == "low" then low = true end
	end
	if inCombat then
		SetStatus(missing and NOTREADY_ICON or COMBAT_ICON)
	elseif missing and not C.flag(UnitIsDeadOrGhost, false, "player") then
		SetStatus(NOTREADY_ICON)
	elseif not any then
		SetStatus(LOGO_ICON)
	elseif missing or waiting then
		SetStatus(WAIT_ICON)
	else
		SetStatus(READY_ICON)
	end
	if not inCombat and low and not missing then icon:SetVertexColor(1, 0.6, 0) else icon:SetVertexColor(1, 1, 1) end
	hotkey:SetText(self:KeyShort() or "")
end

function C:UpdateUI()
	if not self.uiReady or not self.char then return end
	local inCombat = InCombatLockdown()
	if not inCombat then self:LayoutHUD() end
	for key, p in pairs(pips) do
		if p:IsShown() then setPip(p, self:StateFor(key)) end
	end
	self:DrawHUD(inCombat)
	if self.RefreshWindow then self:RefreshWindow() end
end

local flashes = 0
function C:Flash(seconds)
	if not hud:IsShown() then return end
	flashes = flashes + 1
	local mine = flashes
	pulse:Play()
	C_Timer.After(seconds or 4, function()
		if mine ~= flashes then return end -- a later flash runs its own time
		pulse:Stop()
		glow:SetAlpha(0)
	end)
end

---------------------------------------------------------------------------
-- Combat
---------------------------------------------------------------------------
C:On("PLAYER_REGEN_DISABLED", function(self)
	-- Last moment the buttons may be changed: for the fight each icon on the bar (every potion slot
	-- among them) uses its own item; your key and the status icon use nothing.
	if secureReady and self.char then
		ClearAction(keyButton)
		ClearAction(button)
		self.potionsArmed, self.toldCombat = nil, nil
		for key, p in pairs(pips) do
			p.armed = p:IsShown() and ArmItem(p, self:StateFor(key)) or nil
			if p.armed and p.def.cat == "potion" then self.potionsArmed = true end
		end
	end
	self:MarkDirty()
end)

C:On("PLAYER_REGEN_ENABLED", function(self)
	self.potionsArmed = nil
	if secureReady then
		ClearAction(keyButton)
		ClearAction(button)
		for _, p in pairs(pips) do
			p.armed = nil
			ClearAction(p)
		end
	end
	if self.uiReady then
		if self.pendingPlace or not secureReady then self:PlaceHUD() end
		laidOut = nil
		self:LayoutHUD()
	end
	self:MarkDirty()
end)

C:On("UPDATE_BINDINGS", function(self) self:MarkDirty() end)
