-- Bar None: /keys, the window. Your keys on the left, who each kind of spell goes to on the right.

local _, ns = ...
local B = ns.B

local ROWS, ROW_H = 14, 22
local LEFT_W, RIGHT_W, PAD = 470, 330, 16
local win
local offset = 0

local function Label(parent, font, justify, width)
	local t = parent:CreateFontString(nil, "OVERLAY", font)
	t:SetJustifyH(justify or "LEFT")
	t:SetWordWrap(false)
	if width then t:SetWidth(width) end
	return t
end

local function Tip(owner, title, ...)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(title)
	for i = 1, select("#", ...) do GameTooltip:AddLine((select(i, ...)), 1, 1, 1, true) end
	GameTooltip:Show()
end
local function HideTip() GameTooltip:Hide() end

-- A flat button showing an order; left-click for the next one, right-click for the one before.
local function OrderButton(parent, width, step)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, ROW_H - 3)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1, 0.08)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.12)
	b.text = Label(b, "GameFontHighlightSmall", "LEFT", width - 10)
	b.text:SetPoint("LEFT", 5, 0)
	b:SetScript("OnClick", function(_, mouse) step(mouse == "RightButton" and -1 or 1) end)
	b:SetScript("OnLeave", HideTip)
	return b
end

-- The next preset after the current one. With inherit, "use the default" is one of the stops.
local function Step(side, current, by, inherit)
	local presets = B.PRESETS[side]
	local at = inherit and 0 or 1
	for i, p in ipairs(presets) do if p == current then at = i end end
	local first = inherit and 0 or 1
	at = at + by
	if at > #presets then at = first elseif at < first then at = #presets end
	return presets[at] -- nil at 0
end

local function BuildKeyRow(i)
	local r = CreateFrame("Frame", nil, win)
	r:SetSize(LEFT_W, ROW_H)
	r:SetPoint("TOPLEFT", win, "TOPLEFT", PAD, -62 - (i - 1) * ROW_H)
	r:EnableMouse(true)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(18, 18)
	r.icon:SetPoint("LEFT", 0, 0)
	r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	r.key = Label(r, "GameFontNormalSmall", "LEFT", 88)
	r.key:SetPoint("LEFT", 24, 0)
	r.spell = Label(r, "GameFontHighlightSmall", "LEFT", 128)
	r.spell:SetPoint("LEFT", 116, 0)
	r.order = OrderButton(r, 190, function(by)
		local bind = r.bind
		if B.KIND[bind.kind].side == "none" then return end
		bind.order = Step(B.KIND[bind.kind].side, bind.order, by, true)
		B:Changed()
	end)
	r.order:SetPoint("LEFT", 248, 0)
	r.order:SetScript("OnEnter", function(self)
		Tip(self, r.bind.spell, "Who this key casts on, tried in order.",
			"Click to change it for this key only. Grey means it follows the setting for " ..
			B.KIND[r.bind.kind].label:lower() .. ".")
	end)
	r.remove = CreateFrame("Button", nil, r, "UIPanelCloseButton")
	r.remove:SetSize(20, 20)
	r.remove:SetPoint("LEFT", 442, 0)
	r.remove:SetScript("OnClick", function() B:Remove(r.bind.key) end)
	-- The spell's own tooltip, so you can give it another key from here too
	r:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		if pcall(GameTooltip.SetSpellByID, GameTooltip, self.bind.id) then GameTooltip:Show() end
	end)
	r:SetScript("OnLeave", HideTip)
	return r
end

local function BuildKindRow(i, kind)
	local r = CreateFrame("Frame", nil, win)
	r:SetSize(RIGHT_W, ROW_H)
	r:SetPoint("TOPLEFT", win, "TOPLEFT", PAD + LEFT_W + 20, -62 - (i - 1) * ROW_H)
	r.label = Label(r, "GameFontNormalSmall", "LEFT", 110)
	r.label:SetPoint("LEFT", 0, 0)
	r.label:SetText(kind.label)
	r.order = OrderButton(r, 210, function(by)
		local new = Step(kind.side, B:KindOrder(kind.key), by, false)
		B.db.orders[kind.key] = new ~= kind.default and new or nil
		B:Changed()
	end)
	r.order:SetPoint("LEFT", 116, 0)
	r.order:SetScript("OnEnter", function(self)
		Tip(self, kind.label, "Who these spells go to, tried in order, on every key that doesn't have its own setting.",
			"Click to change it.")
	end)
	r.kind = kind
	return r
end

local function BuildWindow()
	win = CreateFrame("Frame", "BarNoneWindow", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	win:SetFrameStrata("HIGH")
	win:SetSize(PAD * 2 + LEFT_W + 20 + RIGHT_W, 62 + ROWS * ROW_H + 52)
	win:SetPoint("CENTER")
	win:SetClampedToScreen(true)
	win:SetMovable(true)
	win:EnableMouse(true)
	win:EnableMouseWheel(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	win:SetScript("OnMouseWheel", function(_, by)
		offset = offset - by
		B:RefreshWindow()
	end)
	if win.SetBackdrop then
		win:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
		win:SetBackdropColor(0.05, 0.05, 0.06, 0.95)
		win:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
	end
	win:Hide()
	-- Escape closes it, out of combat. In combat what's passed on can't change, so use the X.
	win:SetScript("OnKeyDown", function(self, key)
		if InCombatLockdown() then return end
		local ours = key == "ESCAPE" and not B.binding
		self:SetPropagateKeyboardInput(not ours)
		if ours then
			self:EnableKeyboard(false) -- or, opened again in combat, it would swallow every key
			self:Hide()
		end
	end)

	local title = Label(win, "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", PAD, -12)
	title:SetText("Bar None")
	local version = Label(win, "GameFontDisableSmall")
	version:SetPoint("LEFT", title, "RIGHT", 8, -1)
	version:SetText("v" .. B.version)
	local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)
	close:SetScript("OnClick", function() win:Hide() end)

	local left = Label(win, "GameFontNormal")
	left:SetPoint("TOPLEFT", PAD, -40)
	left:SetText("Your keys (this character)")
	local right = Label(win, "GameFontNormal")
	right:SetPoint("TOPLEFT", PAD + LEFT_W + 20, -40)
	right:SetText("Who each kind goes to")

	win.keys, win.kinds = {}, {}
	for i = 1, ROWS do win.keys[i] = BuildKeyRow(i) end
	for i, kind in ipairs(B.KINDS) do
		if kind.side ~= "none" then win.kinds[#win.kinds + 1] = BuildKindRow(i, kind) end
	end
	win.empty = Label(win, "GameFontDisable")
	win.empty:SetPoint("TOPLEFT", PAD, -70)
	win.empty:SetText("No keys yet. Click Set keys, then hover over a spell and press one.")
	win.more = Label(win, "GameFontDisableSmall")
	win.more:SetPoint("BOTTOMLEFT", PAD + 150, 21)

	win.bind = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
	win.bind:SetSize(130, 24)
	win.bind:SetPoint("BOTTOMLEFT", PAD, 14)
	win.bind:SetScript("OnClick", function()
		if B.binding then B:StopBinding() else B:StartBinding() end
	end)
end

function B:RefreshWindow()
	if not win or not win:IsShown() then return end
	local binds = self.char.binds
	offset = math.max(0, math.min(offset, #binds - ROWS))
	for i, r in ipairs(win.keys) do
		local bind = binds[i + offset]
		r.bind = bind
		if bind then
			local _, _, icon = B.SpellInfo(bind.id)
			r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			r.key:SetText(B.KeyText(bind.key))
			r.spell:SetText(bind.spell .. (bind.rank and (" (" .. bind.rank .. ")") or ""))
			r.order.text:SetText(B.OrderText(self:OrderOf(bind)))
			if bind.order then r.order.text:SetTextColor(1, 1, 1) else r.order.text:SetTextColor(0.6, 0.6, 0.6) end
		end
		r:SetShown(bind ~= nil)
	end
	for _, r in ipairs(win.kinds) do r.order.text:SetText(B.OrderText(self:KindOrder(r.kind.key))) end
	win.empty:SetShown(#binds == 0)
	win.more:SetText(not self.char.enabled and "Off: type /keys on"
		or #binds > ROWS and string.format("%d-%d of %d, scroll for more", offset + 1, offset + ROWS, #binds) or "")
	win.bind:SetText(self.binding and "Done" or "Set keys")
end

local function ArmEscape()
	if InCombatLockdown() then return end
	win:SetPropagateKeyboardInput(true)
	win:EnableKeyboard(true)
end

function B:ToggleWindow()
	if not win then BuildWindow() end
	if win:IsShown() then
		win:Hide()
		return
	end
	ArmEscape()
	win:Show()
	self:RefreshWindow()
end

B:On("PLAYER_REGEN_ENABLED", function()
	if win and win:IsShown() then ArmEscape() end
end)
