-- Mob Mentality: marks on the nameplates themselves. A loose mob's plate gets a pulsing red border
-- and the name of whoever it's on; the mob whose row your cursor is over gets a white one.
--
-- The game's own plate is never changed: the marks are our own frames, attached to it. They're
-- never measured either, since a plate can hide its size and position from addons.

local _, ns = ...
local M = ns.M
local flag = M.flag

local THICK = 2
local RED, WHITE = { 1, 0.15, 0.1 }, { 1, 1, 1 }

local marks = {}  -- [plate frame] = mark; the game reuses its plates, so there are never many
local active = {} -- [nameplate unit] = the mark on it now
M.marks = active

-- What to put the border around: the game's health bar, or the whole plate when another
-- nameplate addon has replaced it.
local function Anchor(plate)
	local uf = plate.UnitFrame
	if type(uf) == "table" and flag(uf.IsShown, false, uf) then
		local bar = uf.HealthBarsContainer or uf.healthBar
		if type(bar) == "table" then return bar end
	end
	return plate
end

local function Build(plate)
	local mark = CreateFrame("Frame", nil, plate)
	mark:SetFrameLevel(plate:GetFrameLevel() + 20)
	mark:SetIgnoreParentAlpha(true) -- the game fades plates that aren't your target
	mark.edges = {}
	local function edge(p1, x1, y1, p2, x2, y2, side)
		local t = mark:CreateTexture(nil, "OVERLAY")
		t:SetPoint(p1, mark, p1, x1, y1)
		t:SetPoint(p2, mark, p2, x2, y2)
		if side then t:SetWidth(THICK) else t:SetHeight(THICK) end
		mark.edges[#mark.edges + 1] = t
	end
	edge("TOPLEFT", 0, 0, "TOPRIGHT", 0, 0)
	edge("BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 0)
	edge("TOPLEFT", 0, 0, "BOTTOMLEFT", 0, 0, true)
	edge("TOPRIGHT", 0, 0, "BOTTOMRIGHT", 0, 0, true)
	mark.text = mark:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	mark.text:SetPoint("LEFT", mark, "RIGHT", 5, 0)
	mark.text:SetTextColor(1, 0.45, 0.35)
	mark.text:SetShadowOffset(1, -1)
	return mark
end

function M:UnmarkPlate(unit)
	local mark = active[unit]
	if mark then mark:Hide() end
	active[unit] = nil
end

local function Mark(unit, color, text, pulse)
	local mark = active[unit]
	if not mark then
		local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
		if not ok or not plate then
			M.Tally("plate marks", ok and "none" or "error")
			return
		end
		mark = marks[plate]
		if not mark then
			ok, mark = pcall(Build, plate)
			if not ok then
				M.Tally("plate marks", "error")
				return
			end
			marks[plate] = mark
		end
		mark:ClearAllPoints()
		local on = Anchor(plate)
		ok = pcall(function()
			mark:SetPoint("TOPLEFT", on, "TOPLEFT", -THICK - 1, THICK + 1)
			mark:SetPoint("BOTTOMRIGHT", on, "BOTTOMRIGHT", THICK + 1, -THICK - 1)
		end)
		M.Tally("plate marks", ok and "ok" or "error")
		if not ok then return end
		active[unit] = mark
	end
	for _, t in ipairs(mark.edges) do t:SetColorTexture(color[1], color[2], color[3], 1) end
	mark.text:SetText(text)
	mark.pulse = pulse
	if not pulse then mark:SetAlpha(1) end
	mark:Show()
end

-- Bring the marks in line with the rows. Runs after every change to either.
function M:MarkPlates()
	local want = {}
	if self.db.plates and self.db.enabled then
		if self.moving then
			-- A sample, on your target
			for unit in pairs(self.plates) do
				if flag(UnitIsUnit, false, "target", unit) then want[unit] = { RED, "> Priestbro", true } end
			end
		else
			for _, e in ipairs(self.rows) do
				local unit = e.unit
				if self.plates[unit] and self.plates[unit].entry == e and not e.dead and not e.lost then
					local h = e.state == "loose" and e.holder
					local text = h and ("> " .. (h.name or "?")) or ""
					if e == self.hovered then
						want[unit] = { WHITE, text, false }
					elseif h then
						want[unit] = { RED, text, true }
					end
				end
			end
		end
	end
	for unit in pairs(active) do
		if not want[unit] then self:UnmarkPlate(unit) end
	end
	for unit, w in pairs(want) do Mark(unit, w[1], w[2], w[3]) end
end

function M:PulsePlates()
	local alpha = 0.7 + 0.3 * math.sin(GetTime() * 7)
	for _, mark in pairs(active) do
		if mark.pulse then mark:SetAlpha(alpha) end
	end
end
