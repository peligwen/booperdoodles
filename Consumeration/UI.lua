-- Consumeration: status, Food and all applicable assigned slots, anchored on the left.
--
-- Each icon's border: red = missing, orange = low, yellow = early warning, blue = potion ready, light
-- gray = just used. Top left: stock. Bottom right: time remaining. After each use the whole bar sweeps
-- like an action bar's cooldown: when the sweep is done, the next item can go.
-- The status icon: a green check when everything's up, a red cross when something's missing, a yellow
-- "?" when something's running out, the Consumeration icon while nothing's in your slots or the bar is
-- hidden; crossed swords in combat.
-- In combat the icons can't come and go, so the bar stays as it was when the fight started.
--
-- The mouse works as it does on action bars and bags:
--   Click an icon: use that slot's item (not while its buff is up with time to spare: ctrl-click for
--     that). Shift-click while typing in chat: link it.
--   Right-click an icon: pick its item from your bags. Right-click the status icon or the bar's
--     edge: slots and settings.
--   Shift-drag an icon onto another: change the order. Shift-drag the status icon (or the bar's
--     edge): move the bar (unless /cons lock).
--   Hover for details.
--
-- The icons are secure and can't be changed in combat, so as a fight starts each is set up to use its
-- own item for the whole fight.
-- The bar can't be moved or resized in combat; the icons keep counting from the last reading.

local _, ns = ...
local C = ns.C
local HUGE = C.HUGE

local GREEN, RED, YELLOW, GRAY = { 0.15, 0.8, 0.15 }, { 1, 0.2, 0.2 }, { 1, 210/255, 0 }, { 0.35, 0.35, 0.35 }
local LIGHT = { 0.75, 0.75, 0.75 }
local ORANGE = { 1, 128/255, 0 }
local BLUE = { 0.2, 0.5, 0.95 }
local STATUS_COLORS = { up = GREEN, missing = RED, soon = YELLOW, low = ORANGE, pending = LIGHT, na = GRAY, ready = BLUE, cooldown = GRAY }
-- Across the bar: padding, the status icon, a gap, the slot icons (with a little space between),
-- padding. Up and down: padding, an icon, padding.
local PAD, STATUS, GAP, ICON, STEP = 5, 18, 4, 28, 30
local READY_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
local WAIT_ICON = "Interface\\RaidFrame\\ReadyCheck-Waiting"
local NOTREADY_ICON = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local COMBAT_ICON = "Interface\\Icons\\Ability_DualWield" -- crossed swords
local LOGO_ICON = "Interface\\AddOns\\Consumeration\\Media\\Logo" -- nothing in your slots yet, or hidden

local function BarWidth(n)
	return PAD + STATUS + ((n > 0) and (GAP + n * STEP - (STEP - ICON)) or 0) + PAD
end

-- The bar itself (its edge) takes the shift-drag and the right-click.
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

-- The status icon: how things stand, and something to right-click or move the bar by.
local button = CreateFrame("Button", "ConsumerationButton", hud)
C.button = button

local icon = button:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints()
icon:SetTexture(WAIT_ICON)
button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

local function SetStatus(tex)
	icon:SetTexture(tex)
	if tex == COMBAT_ICON then
		icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	else
		icon:SetTexCoord(0, 1, 0, 1)
	end
end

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
		self:Notice("Can't rearrange the bar in combat.")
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
	if st.status == "pending" then return "Using...", 0.8, 0.8, 0.8 end
	if st.out then return "None left in your bags.", 1, 0.25, 0.25 end
	if st.status == "cooldown" then return "On cooldown: " .. C.FmtLong(st.cd) .. ".", 0.7, 0.7, 0.7 end
	return "Ready. Click to drink it, in combat too.", 0.3, 0.65, 1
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
	if st.status == "pending" then return "Using...", 0.8, 0.8, 0.8 end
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
	-- The cooldown between items, swept as on action buttons (with the game's flash when it's done).
	p.cd = CreateFrame("Cooldown", nil, p, "CooldownFrameTemplate")
	p.cd:SetAllPoints(p.icon)
	if p.cd.SetDrawEdge then p.cd:SetDrawEdge(true) end
	if p.cd.SetSwipeColor then p.cd:SetSwipeColor(0, 0, 0, 0.8) end
	if p.cd.SetHideCountdownNumbers then p.cd:SetHideCountdownNumbers(true) end
	p.def = def
	if not InCombatLockdown() then p:Hide() end
	pips[def.key] = p
end

-- Sweeps an icon while its item has to wait. (In combat only the game knows.)
local function setSweep(p, st)
	local start, dur
	if st and st.assigned and st.status ~= "na" and not st.cd and not InCombatLockdown() then start, dur = C:WaitFor(st) end
	if start then
		if p.sweepStart ~= start or p.sweepDur ~= dur then
			p.sweepStart, p.sweepDur = start, dur
			p.cd:SetCooldown(start, dur)
		end
	elseif p.sweepStart then
		-- One that ran its time ends by itself, with its flash; only one cut short is cleared.
		if p.sweepStart + p.sweepDur > GetTime() then p.cd:Clear() end
		p.sweepStart, p.sweepDur = nil, nil
	end
end

local WHITE = { 1, 1, 1 }
local function setPip(p, st)
	setSweep(p, st)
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
-- carry "*" so they work whatever modifier is held (ctrl on an icon);
-- only the left button ever uses anything.
---------------------------------------------------------------------------
local function ClearAction(b)
	b:SetAttribute("*type1", nil)
	b:SetAttribute("*item1", nil)
	b:SetAttribute("*target-slot1", nil)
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

-- Sets a button up to use a slot's item on this click. False when it isn't in your bags.
local function SetAction(b, st)
	local bag, slot = C:FindInBags(st.item)
	if not bag then return false end
	b:SetAttribute("*type1", "item")
	b:SetAttribute("*item1", bag .. " " .. slot)
	if st.def.inv then b:SetAttribute("*target-slot1", st.def.inv) end
	return true
end

-- An icon. Click: use that slot's item, unless its buff is up with time to spare; ctrl-click: use it anyway.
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
	self.why, self.link = nil, nil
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
	if st and SetAction(self, st) then
		-- Before the click goes through, so a refusal heard during it takes these back.
		C:MarkPending(st)
		C:StartGap(st)
	else
		self.why = why
	end
end

local function PipPostClick(self, mouse, down)
	if down then return end
	if mouse == "RightButton" then
		C:OpenSlotMenu(self.def.key, self, true)
		return
	end
	if InCombatLockdown() then
		if mouse == "LeftButton" and not self.armed then
			C:Notice(self.def.label .. ": nothing to use this fight.")
		end -- otherwise it went (or the game says why not)
		return
	end
	ClearAction(self)
	if self.link then
		C.LinkInChat(PipItem(self))
	elseif self.why then
		C:Notice(self.why)
	end -- nothing said: it went, something else just did, or that was a drag
	self.why, self.link = nil, nil
	pcall(C.Evaluate, C) -- show it right away
	C_Timer.After(0.5, function() C:MarkDirty() end)
end

local function ButtonOnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine("Consumeration")
	if not C.char then
		GameTooltip:Show()
		return
	end
	local any, need = false, false
	for _, st in ipairs(C.states) do
		if st.assigned and st.def.cat ~= "potion" then
			any = true
			if C:NeedsAttention(st) then
				need = true
				GameTooltip:AddDoubleLine(C:SlotItemName(st.key), C:StateText(st), 1, 1, 1)
			end
		end
	end
	if not any then
		GameTooltip:AddLine("Right-click an icon to pick its item.", 1, 1, 1)
	elseif not need then
		GameTooltip:AddLine("Everything's up.", 0.2, 1, 0.2)
	end
	GameTooltip:AddLine(" ")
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
	button:SetSize(STATUS, STATUS)
	button:SetPoint("LEFT", hud, "LEFT", PAD, 0)
	button:RegisterForClicks("RightButtonUp")
	button:SetScript("OnClick", function() C:ToggleWindow() end)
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
		self.pendingPlace = true -- the bar holds secure buttons: move it after combat
		return
	end
	self.pendingPlace = nil
	local db = self.db
	hud:ClearAllPoints()
	hud:SetPoint(db.point or "CENTER", UIParent, db.relPoint or db.point or "CENTER", db.x or 0, db.y or -260)
	hud:SetScale(db.scale or 1)
	self:MarkDirty()
end

-- Which icons are out and how big the bar is. Hidden, or somewhere it doesn't show (in raids, in groups):
-- the Consumeration icon stays, to right-click or move.
local laidOut
local iconOnly = false -- as last laid out: joining or leaving a group mid-fight waits for its end
function C:LayoutHUD()
	if InCombatLockdown() or not SetupSecure() then
		self.pendingLayout = true -- the bar holds secure buttons: resize it after combat
		return
	end
	self.pendingLayout = nil
	iconOnly = not self:InContext()
	local defs = {}
	for _, d in ipairs(iconOnly and {} or self:ActiveDefs()) do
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
		hud:SetSize(BarWidth(#defs), PAD * 2 + (iconOnly and STATUS or ICON)) -- ends right after the last icon
		laidOut = sig
	end
	if not hud:IsShown() then hud:Show() end
end

function C:InitUI()
	self.uiReady = true
	self:PlaceHUD()
	self:LayoutHUD()
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
-- The status icon: the Consumeration icon while the bar is hidden or nothing's in your slots; in
-- combat, crossed swords (a red cross once something should have run out); otherwise a red cross when
-- something's missing, a yellow "?" while something's running out (or you're dead), and a green check
-- when everything's up. While the last thing you used is on its way it stays as it was.
function C:DrawHUD(inCombat)
	local any, missing, pending, waiting, low = false, false, false, false, false
	for _, st in ipairs(self.states) do
		if st.assigned then any = true end
		if st.assigned and st.status == "missing" then missing = true end
		if st.status == "pending" and st.def.cat ~= "potion" then pending = true end
		if st.status == "soon" or (st.stage and st.stage ~= "up") then waiting = true end
		if st.assigned and st.stage == "low" then low = true end
	end
	if pending and not (inCombat or iconOnly or missing or waiting) then return end
	if iconOnly or not (any or inCombat) then
		SetStatus(LOGO_ICON)
	elseif inCombat then
		SetStatus(missing and NOTREADY_ICON or COMBAT_ICON)
	elseif missing and not C.flag(UnitIsDeadOrGhost, false, "player") then
		SetStatus(NOTREADY_ICON)
	elseif missing or waiting then
		SetStatus(WAIT_ICON)
	else
		SetStatus(READY_ICON)
	end
	if low and not (inCombat or iconOnly or missing) then icon:SetVertexColor(1, 0.6, 0) else icon:SetVertexColor(1, 1, 1) end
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
	if not self:InContext() then return end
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
	-- Last moment the buttons may be changed: for the fight each icon on the bar uses its own item.
	if secureReady and self.char then
		for key, p in pairs(pips) do
			p.armed = p:IsShown() and ArmItem(p, self:StateFor(key)) or nil
		end
	end
	self:MarkDirty()
end)

C:On("PLAYER_REGEN_ENABLED", function(self)
	if secureReady then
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
