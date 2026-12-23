-- PallyProof: assignment window. One row per paladin: a blessing per class, an aura and a judgement.

local _, ns = ...
local PP = ns.PP

local CELL, GAP, NAME_W, PAD = 26, 2, 122, 14
local CLASS_X = PAD + NAME_W
local AURA_X = CLASS_X + 9 * (CELL + GAP) + 12
local JUDGE_X = AURA_X + CELL + GAP
local WIDTH = JUDGE_X + CELL + PAD
local TOP = 62

local win
local rows = {}

local function cycle(list, current, dir, allowed)
	local idx = 1
	for i, v in ipairs(list) do
		if v == current then idx = i end
	end
	for _ = 1, #list do
		idx = (idx - 1 + dir) % #list + 1
		if allowed(list[idx]) then return list[idx] end
	end
	return current
end

local AURA_CYCLE = { 0, 1, 2, 3, 4, 5, 6, 7 }
local JUDGE_CYCLE = { 0, 1, 2, 3, 4 }

local function denied(name)
	PP:Print("only the leader or an assistant can change " .. name .. " (unless they turn on Free assign).")
end

local function onCellClick(self, mouse)
	local name, kind = self.name, self.kind
	if not name then return end
	if not PP:CanControl(name) then return denied(name) end
	local dir = (mouse == "RightButton") and -1 or 1
	if kind == "class" then
		local cur = PP:ClassBlessing(name, self.c)
		if IsShiftKeyDown() then
			PP:SetAllClasses(name, cur)
		else
			PP:SetClassBlessing(name, self.c, cycle(PP.BLESSING_CYCLE, cur, dir, function(b)
				return b == 0 or PP:PaladinKnows(name, b)
			end))
		end
	elseif kind == "aura" then
		PP:SetAura(name, cycle(AURA_CYCLE, PP.char.aura[name] or 0, dir, function(a)
			return a == 0 or PP:PaladinKnowsAura(name, a)
		end))
	elseif kind == "judge" then
		PP:SetJudge(name, cycle(JUDGE_CYCLE, PP.char.judge[name] or 0, dir, function() return true end))
	end
	PP:RefreshWindow()
end

local function onCellEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if self.kind == "class" then
		GameTooltip:AddLine(self.name .. " -> " .. (PP.CLASS_TOKENS[self.c]:sub(1, 1) .. PP.CLASS_TOKENS[self.c]:sub(2):lower()))
		GameTooltip:AddLine(self.label or "nothing", 1, 1, 1)
		if self.auto then GameTooltip:AddLine("Automatic: nobody set this, so PallyProof picked it.", 0.7, 0.7, 0.7, true) end
		for _, line in ipairs(self.extra or {}) do GameTooltip:AddLine(line, 0.2, 1, 0.2, true) end
		GameTooltip:AddLine("Click: next  Right-click: previous  Shift-click: this blessing for every class", 0.6, 0.8, 1, true)
	elseif self.kind == "aura" then
		GameTooltip:AddLine(self.name .. " - aura")
		GameTooltip:AddLine(self.label or "none assigned (any aura is fine)", 1, 1, 1)
	else
		GameTooltip:AddLine(self.name .. " - judgement")
		GameTooltip:AddLine(self.label or "no judgement job", 1, 1, 1)
		GameTooltip:AddLine("Keeps this judgement on the boss (judge with the matching seal up). The bar times it in combat. With none, the bar just times whatever judgement you put on.", 0.7, 0.7, 0.7, true)
	end
	GameTooltip:Show()
end

local function makeCell(parent, kind, c)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(CELL, CELL)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.bg:SetColorTexture(0, 0, 0, 0.55)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 1, -1)
	b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b.badge = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	b.badge:SetPoint("BOTTOMRIGHT", -1, 1)
	b.kind, b.c = kind, c
	b:SetScript("OnClick", onCellClick)
	b:SetScript("OnEnter", onCellEnter)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function makeRow(i)
	local r = CreateFrame("Frame", nil, win)
	r:SetSize(WIDTH - 2 * PAD, CELL)
	r:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -(TOP + (i - 1) * (CELL + 4)))
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.name:SetPoint("LEFT", 0, 0)
	r.name:SetWidth(NAME_W - 6)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	r.cells = {}
	for c = 1, PP.MAX_CLASSES do
		local cell = makeCell(r, "class", c)
		cell:SetPoint("LEFT", r, "LEFT", NAME_W + (c - 1) * (CELL + GAP), 0)
		r.cells[c] = cell
	end
	r.aura = makeCell(r, "aura")
	r.aura:SetPoint("LEFT", r, "LEFT", AURA_X - PAD, 0)
	r.judge = makeCell(r, "judge")
	r.judge:SetPoint("LEFT", r, "LEFT", JUDGE_X - PAD, 0)
	return r
end

local function makeButton(parent, text, width, onClick, tip)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	if tip then
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			for line in tostring(type(tip) == "function" and tip() or tip):gmatch("[^\n]+") do
				GameTooltip:AddLine(line, 1, 1, 1, true)
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	return b
end

local ROLE_TEXT = { auto = "Role: Auto (spec)", tank = "Role: TANK", notank = "Role: not tank" }

-- What the role setting is doing right now, for its tooltip.
local function roleNow()
	local tank, source = PP:IsTank()
	local rf = tank == true and "Righteous Fury on" or (tank == false and "Righteous Fury off" or "Righteous Fury left alone")
	if source == "spec" then
		local pts = PP.specPoints
		return "Now: " .. PP:SpecName() .. " spec" .. (pts and (" (" .. table.concat(pts, "/") .. ")") or "") .. ", " .. rf .. "."
	elseif source == "set" then
		return "Now: your setting, " .. rf .. "."
	elseif source == "manual" then
		return "Now: you put Righteous Fury on yourself, so you count as the tank until you leave the group or swap specs."
	elseif PP.specPoints then
		return "Now: no tree has the most points, so your group role decides: " .. rf .. "."
	end
	return "Now: can't read your talents, so your group role decides: " .. rf .. ". /proof debug shows why."
end
local ROLE_NEXT = { auto = "tank", tank = "notank", notank = "auto" }
local GREATER_NEXT = { auto = "on", on = "off", off = "auto" }

local function createWindow()
	win = CreateFrame("Frame", "PallyProofWindow", UIParent, "BackdropTemplate")
	-- Non-paladin leaders only need assignment updates while the window is open.
	win:SetScript("OnShow", function()
		if not PP.isPaladin and not win.refreshTimer then
			win.refreshTimer = C_Timer.NewTicker(0.5, function()
				if PP.dirty then
					PP.dirty = false
					PP:RefreshWindow()
				end
			end)
		end
	end)
	win:SetScript("OnHide", function()
		if win.refreshTimer then win.refreshTimer:Cancel(); win.refreshTimer = nil end
	end)
	win:SetFrameStrata("DIALOG")
	win:SetMovable(true)
	win:EnableMouse(true)
	win:RegisterForDrag("LeftButton")
	win:SetClampedToScreen(true)
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	win:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 24,
		insets = { left = 6, right = 6, top = 6, bottom = 6 },
	})
	win:SetPoint("CENTER")
	win:Hide()
	table.insert(UISpecialFrames, "PallyProofWindow")

	local t = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	t:SetPoint("TOPLEFT", PAD, -14)
	t:SetText("PallyProof")
	win.who = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	win.who:SetPoint("LEFT", t, "RIGHT", 10, -1)

	local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)
	-- This standalone window can hide directly even during combat lockdown.
	close:SetScript("OnClick", function() win:Hide() end)

	win.classHeads = {}
	for c = 1, PP.MAX_CLASSES do
		local h = win:CreateTexture(nil, "ARTWORK")
		h:SetSize(CELL - 4, CELL - 4)
		h:SetPoint("TOPLEFT", win, "TOPLEFT", CLASS_X + (c - 1) * (CELL + GAP) + 2, -38)
		h:SetTexture(PP.CLASS_ICONS[c])
		h:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		win.classHeads[c] = h
	end
	local ah = win:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	ah:SetPoint("TOPLEFT", win, "TOPLEFT", AURA_X - 2, -44)
	ah:SetText("Aura")
	local jh = win:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	jh:SetPoint("TOPLEFT", win, "TOPLEFT", JUDGE_X - 2, -44)
	jh:SetText("Judge")

	win.empty = win:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	win.empty:SetPoint("TOPLEFT", PAD, -TOP - 4)
	win.empty:SetText("No paladins in your group.")

	-- footer
	win.footer = CreateFrame("Frame", nil, win)
	win.footer:SetSize(WIDTH - 2 * PAD, 100)
	win.auto = makeButton(win.footer, "Auto-assign", 110, function() PP:AutoAssign(); PP:RefreshWindow() end,
		"Kings > Wisdom > Might for mana users, Kings > Might for warriors and rogues; Light and Sanctuary with spare paladins. Shamans, druids and paladins follow the spec most of them have here. Also hands out auras and Wisdom/Light/Crusader judgements. Only changes paladins you're allowed to.")
	win.auto:SetPoint("TOPLEFT", 0, 0)
	win.report = makeButton(win.footer, "Report to chat", 110, function() PP:Report() end,
		"Posts everyone's blessings, auras and judgements to raid/party chat.")
	win.report:SetPoint("LEFT", win.auto, "RIGHT", 6, 0)
	win.clear = makeButton(win.footer, "Clear", 80, function() PP:ClearAssignments(); PP:RefreshWindow() end,
		"Leader/assist: clears everyone (PallyPower users too). Otherwise clears only you, so you go back to automatic.")
	win.clear:SetPoint("LEFT", win.report, "RIGHT", 6, 0)
	win.free = makeButton(win.footer, "", 122, function()
		PP.db.freeAssign = not PP.db.freeAssign
		PP:SendSelfInfo()
		PP:RefreshWindow(true)
	end, "Lets any paladin in your group change your assignments, not just the leader. Off by default.")
	win.free:SetPoint("LEFT", win.clear, "RIGHT", 6, 0)
	win.role = makeButton(win.footer, "", 130, function()
		PP.db.role = ROLE_NEXT[PP.db.role] or "auto"
		PP:MarkDirty()
		PP:RefreshWindow(true)
	end, function()
		return "Click to switch: Auto (spec) / Tank / Not tank.\nAuto (spec): follows your spec (the tree with the most points). Protection keeps Righteous Fury on, Holy and Retribution take it off, and swapping specs switches it. With no talents to go by, your group/raid role decides.\nTank: always on. Not tank: always off.\n" .. roleNow()
	end)
	win.role:SetPoint("TOPLEFT", win.auto, "BOTTOMLEFT", 0, -6)
	win.greater = makeButton(win.footer, "", 128, function()
		PP.char.greater = GREATER_NEXT[PP:GreaterSetting()] or "auto"
		PP:Print("Greater Blessings: " .. (PP:GreaterText()))
		PP:MarkDirty()
		PP:RefreshWindow(true)
	end, "Greater Blessings cover a whole class with one cast. Auto: on in a party or raid when you have the Reagent Economy legacy talent (no Symbols of Kings needed). On: always in a party or raid. Off: never. Personal exceptions and low-level players still get normal blessings. You can also click the blessings light on the bar.")
	win.greater:SetPoint("LEFT", win.role, "RIGHT", 6, 0)
	win.specs = makeButton(win.footer, "", 104, function()
		PP:SetSpecs(not PP:SpecsOn())
		PP:RefreshWindow(true)
	end, function()
		local text = "Shamans, druids and paladins get the blessings their spec wants: Enhancement, Feral and Retribution Kings > Might > Wisdom, the other specs Kings > Wisdom > Might. Specs come from inspecting them (out of combat, in range), from other PallyProof paladins, or until then from a druid's form or the group role. When their class gets a blessing their spec doesn't want, they get a normal blessing instead. Click to turn " .. (PP:SpecsOn() and "off." or "on.")
		if PP:SpecsOn() then
			local lines = PP:SpecLines()
			if #lines > 0 then text = text .. "\n" .. table.concat(lines, "\n") end
		end
		return text
	end)
	win.specs:SetPoint("LEFT", win.greater, "RIGHT", 6, 0)
	win.hint = win.footer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	win.hint:SetPoint("TOPLEFT", win.role, "BOTTOMLEFT", 0, -8)
	win.hint:SetWidth(WIDTH - 2 * PAD)
	win.hint:SetJustifyH("LEFT")
	win.hint:SetText("Click a square to change it (right-click goes back). Faded = automatic. +1 = players who get their spec's blessing instead (hover). Green names run PallyProof, yellow run PallyPower, grey have neither.")
end

local NAME_COLORS = { PallyProof = "|cff55ff55", PallyPower = "|cffffd200" }

function PP:RefreshWindow(force)
	if not win or (not win:IsShown() and not force) then return end
	local pals = self:Paladins()
	local kinds, plan, swaps = self:GroupPlan(force)
	local present = {}
	for _, u in ipairs(self.roster) do
		if u.classID then present[u.classID] = true end
	end
	for c = 1, self.MAX_CLASSES do
		win.classHeads[c]:SetDesaturated(not present[c])
		win.classHeads[c]:SetAlpha(present[c] and 1 or 0.4)
	end
	for i, name in ipairs(pals) do
		local r = rows[i] or makeRow(i)
		rows[i] = r
		r:Show()
		local addon = self:AddonOf(name)
		local color = NAME_COLORS[addon] or "|cff999999"
		r.name:SetText(color .. name .. "|r" .. (self:IsLeader(name) and " |cffffd200*|r" or ""))
		local editable = self:CanControl(name)
		for c = 1, self.MAX_CLASSES do
			local cell = r.cells[c]
			local b, auto = self:ClassBlessing(name, c, plan)
			local d = self.BLESSINGS[b]
			cell.name, cell.auto, cell.label = name, auto and b > 0, d and ("Blessing of " .. d.label) or nil
			cell.icon:SetTexture(d and self:IconOf(d.id, d.icon) or nil)
			cell.icon:SetAlpha((auto and 0.5) or 1)
			cell.icon:SetDesaturated(not editable)
			-- spec exceptions in this class: a count on the square, the names in its tooltip
			local extra = {}
			for _, u in ipairs(self.roster) do
				local sb = u.classID == c and swaps[name] and swaps[name][u.name]
				if sb then
					local k = kinds[u.name]
					extra[#extra + 1] = u.name .. " (" .. ((k and (k.spec or k.short)) or "spec") .. "): Blessing of " .. self.BLESSINGS[sb].label .. " instead"
				end
			end
			cell.extra = extra
			cell.badge:SetText(#extra > 0 and ("+" .. #extra) or "")
		end
		local a = self.char.aura[name] or 0
		r.aura.name, r.aura.label = name, self.AURAS[a] and (self.AURAS[a].label .. " Aura") or nil
		r.aura.icon:SetTexture(self.AURAS[a] and self:IconOf(self.AURAS[a].id, self.AURAS[a].icon) or nil)
		r.aura.icon:SetDesaturated(not editable)
		local j = self.char.judge[name] or 0
		r.judge.name, r.judge.label = name, self.JUDGEMENTS[j] and ("Judgement of " .. self.JUDGEMENTS[j].label) or nil
		r.judge.icon:SetTexture(self.JUDGEMENTS[j] and self:IconOf(self.JUDGEMENTS[j].debuff, self.JUDGEMENTS[j].icon) or nil)
		r.judge.icon:SetDesaturated(not editable)
	end
	for i = #pals + 1, #rows do rows[i]:Hide() end
	win.empty:SetShown(#pals == 0)

	local nrows = math.max(#pals, 1)
	local footerTop = TOP + nrows * (CELL + 4) + 8
	win.footer:ClearAllPoints()
	win.footer:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -footerTop)
	win:SetSize(WIDTH, footerTop + 110)

	if not IsInGroup() then
		win.who:SetText("solo")
	elseif self:IsLeader(self.player) then
		win.who:SetText("you can assign everyone")
	else
		win.who:SetText("not leader/assist: you can change yourself")
	end
	win.role:SetText(ROLE_TEXT[self.db.role] or ROLE_TEXT.auto)
	win.free:SetText("Free assign: " .. (self.db.freeAssign and "Yes" or "No"))
	win.specs:SetText("Specs: " .. (self:SpecsOn() and "On" or "Off"))
	local gset = self:GreaterSetting()
	local _, gon = self:GreaterText()
	if gset == "auto" then
		win.greater:SetText("Greater: Auto (" .. ((self:GreaterAutoDefault() and "on") or "off") .. ")")
	else
		win.greater:SetText("Greater: " .. (gset == "on" and "On" or "Off") .. ((gset == "on" and not gon) and "*" or ""))
	end
end

function PP:ToggleWindow()
	if not win then createWindow() end
	if win:IsShown() then
		win:Hide()
	else
		self:UpdateRoster()
		win:Show()
		self:RefreshWindow()
	end
end
