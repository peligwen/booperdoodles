-- Mob Mentality: the list window. It never catches the mouse, so clicks and mouseover casts go
-- through it (/mobs move is the exception, for dragging it). To light up the plate of the mob whose
-- row you're over, it just looks where the cursor is.
--
-- Names and health can be hidden values. They go straight into SetText and SetValue, and nothing
-- here reads them back. A bar that has been given one also hides its own size and position, so
-- nothing is anchored to the bars.

local _, ns = ...
local M = ns.M
local issecret = M.issecret

local WIDTH, ROW, GAP, HEADER = 270, 18, 2, 16

local LOOKS = {
	loose   = { 0.95, 0.20, 0.15, tag = "LOOSE" },
	onyou   = { 0.95, 0.20, 0.15, tag = "ON YOU" },
	slip    = { 1.00, 0.60, 0.10, tag = "slipping" },
	careful = { 1.00, 0.60, 0.10, tag = "careful" },
	safe    = { 0.25, 0.70, 0.30, tag = "safe" },
	held    = { 0.30, 0.50, 0.75, tag = "" },
	unknown = { 0.45, 0.45, 0.45, tag = "?" },
	lost    = { 0.30, 0.30, 0.30, tag = "" },
	dead    = { 0.30, 0.30, 0.30, tag = "dead" },
}
local REACH_ALPHA = { near = 1, mid = 0.75, far = 0.4 }

local frame, rows = nil, {}
local drawn = {} -- [i] = the entry on row i

local function Text(parent, justify, font)
	local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	t:SetJustifyH(justify)
	t:SetWordWrap(false)
	return t
end

local function BuildRow(i)
	local r = CreateFrame("Frame", nil, frame)
	r:SetSize(WIDTH, ROW)
	r:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -HEADER - (i - 1) * (ROW + GAP))
	r.bg = r:CreateTexture(nil, "BACKGROUND")
	r.bg:SetAllPoints(r)
	r.bg:SetColorTexture(0, 0, 0, 0.55)
	r.bar = CreateFrame("StatusBar", nil, r)
	r.bar:SetAllPoints(r)
	r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	-- Above the bar, but anchored to the row
	local top = CreateFrame("Frame", nil, r)
	top:SetAllPoints(r)
	top:SetFrameLevel(r.bar:GetFrameLevel() + 2)
	r.stripe = top:CreateTexture(nil, "ARTWORK")
	r.stripe:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
	r.stripe:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
	r.stripe:SetWidth(4)
	r.target = top:CreateTexture(nil, "BACKGROUND")
	r.target:SetAllPoints(r)
	r.target:SetColorTexture(1, 1, 1, 0.18)
	r.name = Text(top, "LEFT")
	r.name:SetPoint("LEFT", r, "LEFT", 9, 0)
	r.name:SetWidth(116)
	r.arrow = Text(top, "CENTER")
	r.arrow:SetPoint("LEFT", r, "LEFT", 126, 0)
	r.arrow:SetText(">")
	r.on = Text(top, "LEFT")
	r.on:SetPoint("LEFT", r, "LEFT", 138, 0)
	r.on:SetWidth(78)
	r.tag = Text(top, "RIGHT")
	r.tag:SetPoint("RIGHT", r, "RIGHT", -4, 0)
	r.tag:SetWidth(52)
	rows[i] = r
	return r
end

function M:BuildList()
	if frame then return end
	frame = CreateFrame("Frame", "MobMentalityFrame", UIParent)
	frame:SetSize(WIDTH, HEADER)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(false)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(f) if M.moving then f:StartMoving() end end)
	frame:SetScript("OnDragStop", function(f)
		f:StopMovingOrSizing()
		local point, _, relPoint, x, y = f:GetPoint(1)
		if type(x) == "number" and type(y) == "number" then
			local db = M.db
			db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
		end
	end)
	frame.title = Text(frame, "LEFT", "GameFontNormalSmall")
	frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
	frame.more = Text(frame, "RIGHT", "GameFontDisableSmall")
	frame.more:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
	frame:Hide()
	self.frame = frame
	self:PlaceList()
end

function M:PlaceList()
	local db = self.db
	frame:SetScale(db.scale)
	frame:ClearAllPoints()
	frame:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
end

-- A hidden value can be drawn but not tested, so "or" is only for plain ones.
local function SetName(fs, name)
	if issecret(name) then fs:SetText(name) else fs:SetText(name or "?") end
end

local function DrawHealth(r, unit)
	local ok = pcall(function()
		r.bar:SetMinMaxValues(0, UnitHealthMax(unit))
		r.bar:SetValue(UnitHealth(unit))
	end)
	M.Tally("health bar", ok and "ok" or "error")
	if not ok then
		pcall(r.bar.SetMinMaxValues, r.bar, 0, 1)
		pcall(r.bar.SetValue, r.bar, 1)
	end
end

-- Who it's on: whoever holds its threat, or failing that whoever it's looking at.
local function DrawHolder(r, e)
	local h = e.holder
	if h then
		local text = h.unit == "player" and "You" or h.name or "?"
		r.on:SetText((h.pet and h.mine) and "Your pet" or text)
		r.arrow:Show()
		return
	end
	local unit = e.unit .. "target"
	if M.flag(UnitExists, false, unit) then
		local ok, name = pcall(UnitName, unit)
		if ok then
			SetName(r.on, name)
			r.arrow:Show()
			return
		end
	end
	r.on:SetText("")
	r.arrow:Hide()
end

local function DrawRow(r, e, now)
	local gone = e.dead and "dead" or e.lost and "lost"
	local look = LOOKS[gone or e.state] or LOOKS.unknown
	r.stripe:SetColorTexture(look[1], look[2], look[3], 1)
	r.bar:SetStatusBarColor(look[1], look[2], look[3], 0.45)
	SetName(r.name, e.name)
	r.tag:SetText(look.tag)
	r.tag:SetTextColor(math.min(1, look[1] + 0.2), math.min(1, look[2] + 0.2), math.min(1, look[3] + 0.2))
	r.target:SetShown((e.isTarget or e == M.hovered) and true or false)
	if gone then
		pcall(r.bar.SetMinMaxValues, r.bar, 0, 1)
		pcall(r.bar.SetValue, r.bar, 0)
		r.arrow:Hide()
		r.on:SetText(e.lost and not e.dead and string.format("seen %ds ago", now - e.lost) or "")
		r:SetAlpha(0.4)
	else
		if e.sample then
			r.bar:SetMinMaxValues(0, 1)
			r.bar:SetValue(e.sample)
		else
			DrawHealth(r, e.unit)
		end
		DrawHolder(r, e)
		-- A loose mob stays easy to read however far it has run
		local alpha = REACH_ALPHA[e.reach] or 1
		if e.state == "loose" and alpha < 0.65 then alpha = 0.65 end
		r:SetAlpha(alpha)
	end
	r:Show()
end

local function Show(list, loose, title)
	local now = GetTime()
	local shown = math.min(#list, M.db.rows)
	for i = 1, shown do
		DrawRow(rows[i] or BuildRow(i), list[i], now)
		drawn[i] = list[i]
	end
	for i = shown + 1, #rows do
		rows[i]:Hide()
		drawn[i] = nil
	end
	frame.title:SetText(title or (loose > 0 and string.format("Enemies %d  |cffff4030%d loose|r", #list, loose))
		or string.format("Enemies %d", #list))
	frame.more:SetText(#list > shown and string.format("+%d more", #list - shown) or "")
	frame:SetHeight(HEADER + shown * (ROW + GAP))
	frame:Show()
end

function M:Draw()
	if not frame then return end
	local list, loose = self:Sorted()
	if not self.db.enabled or #list == 0 then
		frame:Hide()
		wipe(drawn)
		return
	end
	Show(list, loose)
end

-- Which mob's row is the cursor over? True when that has changed.
function M:UpdateHover()
	local over
	if not self.moving and frame:IsShown() and M.flag(frame.IsMouseOver, false, frame) then
		for i, e in pairs(drawn) do
			if M.flag(rows[i].IsMouseOver, false, rows[i]) then over = e break end
		end
	end
	if over == self.hovered then return false end
	self.hovered = over
	for i, e in pairs(drawn) do rows[i].target:SetShown((e.isTarget or e == over) and true or false) end
	return true
end

---------------------------------------------------------------------------
-- /mobs move: sample rows to drag around
---------------------------------------------------------------------------
local you = { unit = "player" }
local SAMPLES = {
	{ name = "Defias Pillager", holder = { unit = "party2", name = "Priestbro" }, state = "loose", reach = "mid", sample = 0.8 },
	{ name = "Defias Mage", holder = you, state = "slip", reach = "near", sample = 0.55, isTarget = true },
	{ name = "Defias Trapper", holder = you, state = "safe", reach = "near", sample = 0.9 },
	{ name = "Defias Overseer", holder = you, state = "safe", reach = "far", sample = 1 },
	{ name = "Defias Runner", ago = 3 },
}

function M:SetMoving(on)
	self.moving = on
	frame:EnableMouse(on)
	if not on then
		frame:StopMovingOrSizing()
		self:Draw()
		return
	end
	for _, s in ipairs(SAMPLES) do
		if s.ago then s.lost = GetTime() - s.ago end
	end
	Show(SAMPLES, 1, "Drag here, then /mobs move")
end
