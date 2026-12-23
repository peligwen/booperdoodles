-- PallyProof: the one button and the status bar.
-- Out of combat, every press works out the next job (aura > Righteous Fury > blessings)
-- just before the click goes through, and casts it. In combat the button does nothing; the bar
-- keeps your Righteous Fury, seal and judgement timers (and, for Retribution, the Unsealed
-- Wrath echo count) running instead.

local _, ns = ...
local PP = ns.PP

local GREEN, RED, YELLOW, GRAY = { 0.15, 0.8, 0.15 }, { 1, 0.2, 0.2 }, { 1, 210/255, 0 }, { 0.35, 0.35, 0.35 }
local STATUS_COLORS = { ok = GREEN, need = RED, low = { 1, 128/255, 0 }, warn = YELLOW, soon = YELLOW, na = GRAY, idle = GRAY, unknown = GRAY }
local ROLE_SOURCES = { set = " (your setting)", manual = " (you cast it yourself)", group = " (group role)", maintank = " (main tank)" }
local HUD_W, ECHO_WIDTH, PIP_STEP = 192, 21, 21

-- Created when the file loads so the key binding always has a button to click.
local hud = CreateFrame("Frame", "PallyProofHUD", UIParent, "BackdropTemplate")
hud:SetSize(HUD_W, 54)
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

local button = CreateFrame("Button", "PallyProofButton", hud, "SecureActionButtonTemplate")
button:SetSize(44, 44)
button:SetPoint("LEFT", hud, "LEFT", 5, 0)
button:RegisterForClicks("AnyUp", "AnyDown")
PP.button = button

local icon = button:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints()
icon:SetTexture(PP.WAIT_ICON)
icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
button:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
count:SetPoint("BOTTOMRIGHT", -2, 2)

local glow = button:CreateTexture(nil, "OVERLAY")
glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
glow:SetBlendMode("ADD")
glow:SetPoint("CENTER")
glow:SetSize(80, 80)
glow:SetAlpha(0)
local pulse = glow:CreateAnimationGroup()
pulse:SetLooping("BOUNCE")
local fade = pulse:CreateAnimation("Alpha")
fade:SetFromAlpha(0)
fade:SetToAlpha(1)
fade:SetDuration(0.35)

-- Text and status lights (not secure, so this is what you drag).
local strip = CreateFrame("Frame", nil, hud)
strip:SetPoint("TOPLEFT", button, "TOPRIGHT", 6, 2)
strip:SetPoint("BOTTOMRIGHT", hud, "BOTTOMRIGHT", -5, 4)
strip:EnableMouse(true)
strip:RegisterForDrag("LeftButton")

local title = strip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", 0, -2)
title:SetPoint("RIGHT", strip, "RIGHT", 0, 0)
title:SetJustifyH("LEFT")
title:SetWordWrap(false)

-- Use the smaller game font only for titles that would otherwise be cut off.
local lastTitle
local function setTitle(text)
	if text == lastTitle then return end
	lastTitle = text
	title:SetFontObject("GameFontNormal")
	title:SetText(text)
	if title:IsTruncated() then title:SetFontObject("GameFontNormalSmall") end
end

local PIPS = { "aura", "rf", "bless", "seal", "echo", "judge" }
local PIP_NAMES = { aura = "Aura", rf = "Righteous Fury", bless = "Blessings", seal = "Seal", echo = "Unsealed Wrath echoes", judge = "Judgement" }
local pips = {}
for _, key in ipairs(PIPS) do
	local p = CreateFrame("Frame", nil, strip)
	p:SetSize(18, 18)
	p.bg = p:CreateTexture(nil, "BACKGROUND")
	p.bg:SetAllPoints()
	p.bg:SetColorTexture(0.3, 0.3, 0.3, 1)
	p.icon = p:CreateTexture(nil, "ARTWORK")
	p.icon:SetPoint("TOPLEFT", 2, -2)
	p.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	p.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	p.text = p:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	p.text:SetPoint("BOTTOMRIGHT", 3, -2)
	p.tag = p:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	p.tag:SetPoint("TOPLEFT", -2, 3)
	p.key = key
	p:EnableMouse(true)
	p:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(PIP_NAMES[self.key])
		if self.tip then GameTooltip:AddLine(self.tip, 1, 1, 1, true) end
		if self.key == "bless" then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Greater Blessings: " .. (PP:GreaterText()), 1, 0.82, 0, true)
			GameTooltip:AddLine("Click to switch Greater Blessings on/off", 0.6, 0.8, 1)
		end
		GameTooltip:Show()
	end)
	p:SetScript("OnLeave", function() GameTooltip:Hide() end)
	p:SetScript("OnMouseUp", function(_, mouse)
		if mouse == "RightButton" then PP:ToggleWindow() end
	end)
	pips[key] = p
end
pips.bless:SetScript("OnMouseUp", function(self, mouse)
	if mouse == "RightButton" then return PP:ToggleWindow() end
	if mouse ~= "LeftButton" then return end
	PP:ToggleGreater()
	PP:Tick(true)
	if self:IsMouseOver() then self:GetScript("OnEnter")(self) end
end)
-- The echo light only shows for Retribution with Unsealed Wrath; the bar grows to fit it.
local echoLaidOut
local function layoutPips(showEcho)
	local x = 0
	for _, key in ipairs(PIPS) do
		local p = pips[key]
		p:ClearAllPoints()
		if key ~= "echo" or showEcho then
			p:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", x, 1)
			p:Show()
			x = x + PIP_STEP
		else
			p:Hide()
		end
	end
	hud:SetWidth(HUD_W + (showEcho and ECHO_WIDTH or 0))
	lastTitle = nil
	echoLaidOut = showEcho
end
layoutPips(false)

local function setPip(key, status, tex, text, tip)
	local p = pips[key]
	local color = STATUS_COLORS[status] or GRAY
	p.bg:SetColorTexture(color[1], color[2], color[3], 1)
	p.icon:SetTexture(tex)
	p.icon:SetDesaturated(status == "na" or status == "idle" or status == "unknown")
	p.icon:SetAlpha((status == "na") and 0.45 or 1)
	p.text:SetText(text or "")
	p.tip = tip
end

---------------------------------------------------------------------------
-- The echo count drawn by the game itself. Forever hides your buffs from addons in combat,
-- but the client's own aura containers still draw them. One per Echo buff, all on the echo
-- light; they only show while that Echo is on you. If the client can't build them, the light
-- shows PallyProof's own count instead.
---------------------------------------------------------------------------
local echoHolder, echoContainers = nil, {}

local function styleEchoButton(b)
	b:SetSize(18, 18)
	b:EnableMouse(false)
	local tex = b:CreateTexture(nil, "ARTWORK") -- the game wants an icon; only the number is drawn
	tex:SetAllPoints()
	tex:SetAlpha(0)
	b:SetIcon(tex)
	local fs = b:CreateFontString(nil, "OVERLAY")
	if _G.NumberFontNormalSmall then fs:SetFontObject(_G.NumberFontNormalSmall) else fs:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE") end
	fs:SetTextColor(1, 1, 1)
	fs:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 3, -2)
	local fmt = C_StringUtil and C_StringUtil.CreateAbbreviatedNumberFormatter and C_StringUtil.CreateAbbreviatedNumberFormatter()
	if fmt then b:SetApplicationCount(fs, { formatter = fmt }) else b:SetApplicationCount(fs) end
end

local function showEchoCount()
	if not echoHolder then return end
	-- Alpha, not Show/Hide: it's safe on frames holding game-drawn containers, even in combat.
	echoHolder:SetAlpha((PP.echoEngine and echoLaidOut and hud:IsShown()) and 1 or 0)
	local scale = (PP.db and PP.db.hud.scale) or 1
	for _, c in ipairs(echoContainers) do pcall(c.SetScale, c, scale) end -- they don't inherit it
end

function PP:BuildEchoCounters()
	if echoHolder or self.echoEngineFailed or not self.isPaladin then return end
	if InCombatLockdown() then
		self.pendingEchoBuild = true
		return
	end
	if C_AddOns and C_AddOns.LoadAddOn and not PP.flag(C_AddOns.IsAddOnLoaded, false, "Blizzard_AuraContainer") then
		pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
	end
	local holder = CreateFrame("Frame", nil, UIParent)
	holder:SetSize(18, 18)
	holder:SetPoint("TOPLEFT", pips.echo, "TOPLEFT", 0, 0)
	holder:SetFrameStrata(hud:GetFrameStrata() or "MEDIUM")
	holder:SetFrameLevel((hud:GetFrameLevel() or 1) + 20)
	holder:SetAlpha(0)
	local ok, err = pcall(function()
		for _, id in pairs(PP.ECHOES) do
			local c = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
			if c.SetEditModePreviewEnabled then c:SetEditModePreviewEnabled(false) end
			c:SetUnit("player")
			c:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
			c:AddAuraGroup("PallyProofEcho" .. id, "HELPFUL", {
				candidateFilters = { includeSpellIDs = { [id] = true } },
				maxFrameCount = 1,
				layout = { elementSpacing = 0 },
				initializeFrame = function(b)
					local ok2, err2 = pcall(styleEchoButton, b)
					if not ok2 then
						-- Can't draw the number: hide these and show PallyProof's own count.
						pcall(b.SetAlpha, b, 0)
						PP.echoEngine = false
						PP.echoEngineFailed = tostring(err2):sub(1, 120)
						showEchoCount()
						PP:MarkDirty()
					end
				end,
			})
			c:SetEnabled(true)
			echoContainers[#echoContainers + 1] = c
		end
	end)
	echoHolder = holder
	if ok then
		self.echoEngine = true
	else
		-- Leave whatever was built invisible for good and show PallyProof's own count.
		self.echoEngine = false
		self.echoEngineFailed = tostring(err):sub(1, 120)
		echoContainers = {}
	end
	showEchoCount()
end

function PP:LayoutHUD()
	if InCombatLockdown() then
		self.pendingLayout = true -- the bar holds a secure button: resize it after combat
		return
	end
	self.pendingLayout = nil
	layoutPips(self:EchoOn() and true or false)
	showEchoCount()
end

---------------------------------------------------------------------------
-- Clicking
---------------------------------------------------------------------------
local lastPrepare, lastReadySay = 0, 0

local function clearAction(self)
	self:SetAttribute("type1", nil)
	self:SetAttribute("spell1", nil)
	self:SetAttribute("unit1", nil)
	self:SetAttribute("macrotext1", nil)
end

function PP:SayReady()
	if GetTime() - lastReadySay < 2 then return end
	lastReadySay = GetTime()
	if self.state.blocked then
		self:Print("|cffffd200Incomplete|r - " .. self.state.blocked)
	elseif self.state.ready then
		self:Print("|cff33ff33Ready to pull.|r")
		if self.db.readySound and SOUNDKIT and SOUNDKIT.READY_CHECK then pcall(PlaySound, SOUNDKIT.READY_CHECK) end
	end
end

button:SetScript("PreClick", function(self, mouse, down)
	if InCombatLockdown() then return end
	if mouse ~= "LeftButton" then
		clearAction(self)
		return
	end
	local now = GetTime()
	-- A key press arrives as a "down" and an "up" click; plan once, on the down.
	if down == false and now - lastPrepare < 0.6 then return end
	lastPrepare = now
	clearAction(self)
	local ok, err = pcall(PP.Evaluate, PP)
	if not ok then
		geterrorhandler()(err)
		return
	end
	local task = PP.state.tasks and PP.state.tasks[1]
	if not task then
		PP:SayReady()
		return
	end
	if task.kind == "cancel" then
		self:SetAttribute("type1", "macro")
		self:SetAttribute("macrotext1", task.macrotext)
	else
		self:SetAttribute("type1", "spell")
		self:SetAttribute("spell1", task.spell)
		self:SetAttribute("unit1", task.unit)
	end
	PP.pending = { at = now, recipients = PP:CaptureRecipients(task), blessing = task.blessing,
		spellName = task.baseName or task.spell, greaterClass = task.greaterClass, kind = task.kind }
end)

button:SetScript("PostClick", function(_, mouse, down)
	if mouse == "RightButton" and down ~= true then PP:ToggleWindow() end
	local p = PP.pending
	if p and p.kind == "cancel" and GetTime() - p.at < 1 then PP:OnCancelRF() end
	C_Timer.After(0.3, function() PP:MarkDirty() end)
	C_Timer.After(1.2, function() PP:MarkDirty() end)
end)

button:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine("PallyProof")
	local st = PP.state
	if st.inCombat then
		GameTooltip:AddLine("In combat: the button does nothing until combat ends.", 1, 1, 1, true)
	elseif st.tasks and #st.tasks > 0 then
		for i, t in ipairs(st.tasks) do
			if i > 12 then
				GameTooltip:AddLine("...and " .. (#st.tasks - 12) .. " more", 0.8, 0.8, 0.8)
				break
			end
			GameTooltip:AddLine((i == 1 and "Next: " or "Then: ") .. t.label, i == 1 and 1 or 0.85, i == 1 and 0.82 or 0.85, i == 1 and 0 or 0.85)
		end
	elseif st.ready then
		GameTooltip:AddLine("Ready to pull.", 0.2, 1, 0.2)
	end
	if st.blocked and not st.inCombat then
		GameTooltip:AddLine("Incomplete - " .. st.blocked, 1, 0.8, 0.2, true)
	end
	local b = st.bless
	if b and b.away and b.away > 0 then
		GameTooltip:AddLine("Can't reach: " .. table.concat(b.awayNames, ", "), 1, 0.6, 0.2, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Left-click or your key: do the next thing", 0.6, 0.8, 1)
	GameTooltip:AddLine("Right-click: assignments window", 0.6, 0.8, 1)
	GameTooltip:Show()
end)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)

---------------------------------------------------------------------------
-- Moving
---------------------------------------------------------------------------
strip:SetScript("OnDragStart", function()
	if PP.db and not PP.db.hud.locked and not InCombatLockdown() then hud:StartMoving() end
end)
strip:SetScript("OnDragStop", function()
	hud:StopMovingOrSizing()
	local point, _, _, x, y = hud:GetPoint(1)
	PP.db.hud.point, PP.db.hud.x, PP.db.hud.y = point, x, y
end)
strip:SetScript("OnMouseUp", function(_, mouse)
	if mouse == "RightButton" then PP:ToggleWindow() end
end)

function PP:PlaceHUD()
	if InCombatLockdown() then
		self.pendingPlace = true -- the bar holds a secure button: move/show it after combat
		return
	end
	local h = self.db.hud
	hud:ClearAllPoints()
	hud:SetPoint(h.point or "CENTER", UIParent, h.point or "CENTER", h.x or 0, h.y or -200)
	hud:SetScale(h.scale or 1)
	hud:SetShown(self.isPaladin and not h.hidden)
	showEchoCount()
end

function PP:InitHUD()
	self:PlaceHUD()
	self:LayoutHUD()
	self:BuildEchoCounters()
	self.hudReady = true
	self:MarkDirty()
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function fmtTime(s)
	if not s then return "" end
	if s >= 60 then return string.format("%dm", math.floor(s / 60)) end
	return string.format("%d", math.floor(s))
end

-- Keep the complete task description in the button tooltip.
local function taskTitle(task)
	if task.kind == "cancel" then return "Cancel RF" end
	if task.kind == "aura" then return task.label:gsub(" %(none assigned%)$", "") end
	if task.kind == "bless" then
		local target = task.greaterClass and PP.CLASS_SHORT[task.greaterClass] or task.target
		return (task.greater and "G. " or "") .. PP.BLESSINGS[task.blessing].label .. " -> " .. target
	end
	return task.label
end

function PP:UpdateHUD()
	if not self.hudReady or not hud:IsShown() then return end
	local st = self.state
	local tasks = st.tasks or {}

	-- Aura
	local a = st.aura or {}
	local auraIdx = a.want or a.active
	setPip("aura", a.status, auraIdx and self:IconOf(self.AURAS[auraIdx].id, self.AURAS[auraIdx].icon) or self.AURAS[1].icon, nil,
		a.unavailable and "Assigned aura unavailable" or a.want and ("Yours: " .. self.AURAS[a.want].label .. " Aura") or (a.active and (self.AURAS[a.active].label .. " Aura is up (none assigned)")) or "No aura known")

	-- Righteous Fury
	local rf = st.rf or {}
	local from = ROLE_SOURCES[rf.source or ""] or ""
	if rf.source == "spec" then from = " (" .. (self:SpecName() or "your") .. " spec)" end
	local rfTip
	if rf.tank == true then
		rfTip = "You're tanking" .. from .. ": keep it on."
		rfTip = rfTip .. "\nYellow at 10 minutes, orange at 5, red when missing."
		if rf.remaining then
			local seconds = math.ceil(rf.remaining)
			rfTip = rfTip .. string.format("\n%d:%02d remaining", math.floor(seconds / 60), seconds % 60)
				.. (rf.estimated and " (estimated)" or "")
		end
	elseif rf.tank == false then
		rfTip = "You're not tanking" .. from .. ": keep it off." .. (rf.off and " Your key takes it off. Tanking after all? /proof tank" or "")
	else
		rfTip = "Role unknown: left alone. Use /proof tank or /proof notank."
	end
	local rfText = rf.off and "off" or nil
	if rf.tank and rf.remaining and (rf.status == "soon" or rf.status == "low") then
		rfText = rf.remaining >= 60 and (math.ceil(rf.remaining / 60) .. "m") or tostring(math.ceil(rf.remaining))
	end
	setPip("rf", rf.status, self:IconOf(self.RF_ID, self.RF_ICON), rfText, rfTip)

	-- Blessings
	local b = st.bless or {}
	local firstBless
	for _, t in ipairs(tasks) do
		if t.kind == "bless" then firstBless = t.icon break end
	end
	local btip = string.format("%d done, %d to do", b.ok or 0, b.need or 0)
	if st.inCombat then btip = "Tracking blessings in combat. Refreshes resume after combat." end
	if b.remaining then
		local seconds = math.ceil(b.remaining)
		btip = btip .. (seconds > 0 and string.format("\nShortest timer: %d:%02d", math.floor(seconds / 60), seconds % 60)
			or "\nA blessing is missing, expired, or unconfirmed.")
		btip = btip .. "\nYellow at 10 minutes, orange at 5, red when missing."
	end
	if (b.away or 0) > 0 then btip = btip .. ", can't reach: " .. table.concat(b.awayNames, ", ") end
	if (b.tooLow or 0) > 0 then btip = btip .. ", " .. b.tooLow .. " too low level" end
	if b.unknownText then btip = btip .. ". Assigned but not known: " .. b.unknownText end
	setPip("bless", b.status, firstBless or self:IconOf(self.BLESSINGS[3].id, self.BLESSINGS[3].icon),
		((b.need or 0) + (b.away or 0) > 0) and tostring((b.need or 0) + (b.away or 0)) or nil, btip)
	pips.bless.tag:SetText(b.greater and "|cffffd200G|r" or "")

	-- Seal: watches whatever seal is up. Not assigned, not part of prep.
	local s = st.seal or {}
	local sk = s.active or s.last
	local sd = sk and self.SEALS[sk]
	local sealSeconds = s.remaining and math.ceil(s.remaining)
	local stip
	if s.active and sd then
		stip = self:SealText(sk) .. (sealSeconds and (": " .. sealSeconds .. "s left") or "")
		if s.estimated then stip = stip .. " (estimated)" end
	else
		stip = "No seal up" .. (sd and (" (last: " .. self:SealText(sk) .. ")") or "") .. "."
	end
	stip = stip .. "\nYellow at 10 seconds, orange below 5. A missing seal is red in combat and grey out of combat."
	setPip("seal", s.status, sd and self:IconOf(sd.id, sd.icon) or self.SEALS.RIGHTEOUSNESS.icon,
		(s.active and sealSeconds and sealSeconds < 100) and tostring(sealSeconds) or nil, stip)

	-- Only call for a seal switch at 3 echoes.
	local e = st.echo or {}
	if e.shown then
		local seal = e.seal and self.SEALS[e.seal]
		local echoIcon = seal and self:IconOf(seal.id, seal.icon)
		local etip
		if (e.n or 0) > 0 then
			etip = e.n .. (e.n == 1 and " echo" or " echoes") .. " of " .. self:SealText(e.seal) .. " stored"
				.. (e.left and (", " .. fmtTime(e.left) .. "s left") or "") .. "."
			if e.armed then
				etip = etip .. "\nYou switched seals: your next hit releases them."
			elseif e.full then
				etip = etip .. "\nFull: switch to " .. (e.swapTo and self:SealText(e.swapTo) or "another seal")
					.. ". Your next hit then releases all " .. e.n .. "."
			end
		else
			etip = "No echoes stored."
		end
		if not e.exact and st.inCombat then
			etip = etip .. "\n(Counted from your swings: the game hides the buff in combat."
				.. (self.echoEngine and " The number on the light is the game's own count.)" or ")")
		end
		etip = etip .. "\nEach hit stores an echo, up to 3. A hit with a different seal releases them all."
		setPip("echo", e.status, echoIcon or self:IconOf(self.UNSEALED_WRATH_ID, self.UNSEALED_WRATH_ICON),
			(not self.echoEngine and (e.n or 0) > 0) and tostring(e.n) or nil, etip)
	end

	-- Only show the assigned Judgement.
	local j = st.judge or {}
	local jd = j.role and self.JUDGEMENTS[j.role]
	local function jname(d) return "Judgement of " .. d.label end
	local jtip
	if jd then
		jtip = "Your job: " .. jname(jd) .. ". Judge with " .. self:SealText(jd.seal) .. " up."
		if j.other and self.JUDGEMENTS[j.other] then
			jtip = jtip .. "\nYou put " .. jname(self.JUDGEMENTS[j.other]) .. " on this target instead."
		end
	else
		jtip = "No Judgement assigned."
	end
	if j.active and jd then
		jtip = jtip .. "\n" .. jname(jd) .. (j.remaining and (": " .. fmtTime(j.remaining) .. "s left") or " is up")
	elseif j.faded and jd then
		jtip = jtip .. "\n" .. jname(jd) .. " has run out."
	elseif j.status == "unknown" then
		jtip = jtip .. "\nThe game hid your cast, so this can't tell what's on the target."
	end
	if j.estimated then jtip = jtip .. " (timed from your cast; the game hides debuffs in combat)" end
	local jicon = (jd and self:IconOf(jd.debuff, jd.icon))
		or self:IconOf(self.JUDGEMENT_ID, self.JUDGEMENT_ICON)
	setPip("judge", j.status, jicon, j.remaining and fmtTime(j.remaining) or nil, jtip)

	-- Main icon and text
	if st.inCombat then
		count:SetText("")
		if s.status == "need" and not s.active then
			-- No seal: nothing to judge with either, so this comes first.
			icon:SetTexture(sd and self:IconOf(sd.id, sd.icon) or self.COMBAT_ICON)
			setTitle("|cffff3333RESEAL!|r")
			return
		end
		local swapD = e.full and e.swapTo and self.SEALS[e.swapTo]
		if e.shown and e.full then
			-- Echoes full: the switch has to happen before your next swing.
			icon:SetTexture(swapD and self:IconOf(swapD.id, swapD.icon) or self:IconOf(self.UNSEALED_WRATH_ID, self.UNSEALED_WRATH_ICON))
			setTitle("|cffffd200" .. (swapD and ("-> " .. swapD.label) or "Switch seals") .. "|r")
		elseif jd and j.status == "need" then
			icon:SetTexture(self:IconOf(jd.debuff, jd.icon))
			setTitle("|cffff3333JUDGE " .. jd.label:upper() .. "!|r")
		elseif jd and j.status == "soon" then
			icon:SetTexture(self:IconOf(jd.debuff, jd.icon))
			setTitle("|cffffd200Judge " .. jd.label .. " soon|r")
		elseif sd and (s.status == "soon" or s.status == "low") then
			icon:SetTexture(self:IconOf(sd.id, sd.icon))
			local color = s.status == "low" and "|cffff8000" or "|cffffd200"
			setTitle(color .. sd.label .. " fading|r")
		else
			icon:SetTexture(self.COMBAT_ICON)
			setTitle("")
		end
		return
	end
	local task = tasks[1]
	if task then
		icon:SetTexture(task.icon or self.WAIT_ICON)
		count:SetText(#tasks > 1 and tostring(#tasks) or "")
		setTitle("|cffffffff" .. taskTitle(task) .. "|r")
	else
		icon:SetTexture(self.state.ready and self.READY_ICON or self.WAIT_ICON)
		count:SetText("")
		if not self.state.ready then
			setTitle("|cffffd200INCOMPLETE|r")
		else
			setTitle("|cff33ff33READY TO PULL|r")
		end
	end
end

function PP:Flash(seconds)
	pulse:Play()
	C_Timer.After(seconds or 4, function()
		pulse:Stop()
		glow:SetAlpha(0)
	end)
end

---------------------------------------------------------------------------
-- Combat and ready checks
---------------------------------------------------------------------------
PP:On("PLAYER_REGEN_DISABLED", function(self)
	-- Last moment the button may be changed: make sure it can't cast anything in combat.
	clearAction(button)
	self.state.inCombat = true
	self:MarkDirty()
end)

PP:On("PLAYER_REGEN_ENABLED", function(self)
	self.state.inCombat = false
	if self.pendingPlace then
		self.pendingPlace = nil
		self:PlaceHUD()
	end
	if self.pendingLayout then self:LayoutHUD() end
	if self.pendingEchoBuild then
		self.pendingEchoBuild = nil
		self:BuildEchoCounters()
	end
	self:MarkDirty()
end)

PP:On("READY_CHECK", function(self)
	if not self.isPaladin or InCombatLockdown() then return end
	local ok, err = pcall(self.Evaluate, self)
	if not ok then geterrorhandler()(err); return end
	self:UpdateHUD()
	local tasks = self.state.tasks or {}
	if #tasks > 0 then
		local names = {}
		for i, t in ipairs(tasks) do
			if i > 4 then break end
			names[#names + 1] = t.label
		end
		self:Print("|cffff3333NOT READY|r - " .. #tasks .. " thing(s) left: " .. table.concat(names, ", ") .. ((#tasks > 4) and ", ..." or "") .. ". Mash your PallyProof key.")
		self:Flash(6)
	else
		self:SayReady()
	end
end)
