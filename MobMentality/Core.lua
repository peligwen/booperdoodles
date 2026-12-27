-- Mob Mentality: a combat list of the enemies on your group, for WoW: Forever.
-- Core: namespace, safe API reads, saved settings and the update loop.

local ADDON, ns = ...
local M = {}
ns.M = M
_G.MobMentality = M

local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
M.version = (GetMeta and GetMeta(ADDON, "Version")) or "0"

---------------------------------------------------------------------------
-- Safe reads. Forever can refuse a call or hand back a hidden ("secret")
-- value. A secret can be passed to a widget to draw, but comparing it, doing
-- maths with it or using it as a table key raises an error.
---------------------------------------------------------------------------
local issecret = _G.issecretvalue or function() return false end
M.issecret = issecret

-- What the client let us read, counted per place, for /mobs report.
local place = "world"
local function tally(kind, outcome)
	local report = M.db and M.db.report
	if not report then return end
	local here = report[place]
	if not here then here = {} report[place] = here end
	local t = here[kind]
	if not t then t = {} here[kind] = t end
	t[outcome] = (t[outcome] or 0) + 1
end
M.Tally = tally

function M:UpdatePlace()
	local inside, kind = IsInInstance()
	if issecret(inside) or issecret(kind) then return end
	place = inside and type(kind) == "string" and kind or "world"
end

-- The first result of fn, or nil. The second return is true when the game answered but hid it.
local function read(kind, fn, ...)
	if type(fn) ~= "function" then return nil, false end
	local ok, v = pcall(fn, ...)
	if not ok then
		if kind then tally(kind, "error") end
		return nil, false
	end
	if issecret(v) then
		if kind then tally(kind, "hidden") end
		return nil, true
	end
	if kind then tally(kind, v == nil and "none" or "ok") end
	return v, false
end
M.read = read

-- Yes/no query with a fallback when the answer is unavailable.
function M.flag(fn, default, ...)
	local v = read(nil, fn, ...)
	if v == nil then return default end
	return v and true or false
end

function M:Print(fmt, ...)
	local text = select("#", ...) > 0 and string.format(fmt, ...) or fmt
	DEFAULT_CHAT_FRAME:AddMessage("|cffff8040Mob Mentality|r: " .. text)
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local DEFAULTS = {
	enabled = true,
	sort = true,      -- loose mobs first; off keeps the order they joined the fight
	plates = true,    -- mark loose mobs on their nameplates
	rows = 12,
	scale = 1,
	point = "LEFT", relPoint = "LEFT", x = 40, y = 120,
}
M.DEFAULTS = DEFAULTS
local CHAR_DEFAULTS = {
	role = "auto",    -- auto, tank or notank
	range = false,    -- name of the one spell that decides dimming, or false for your spellbook
}

local function fill(t, defaults)
	if type(t) ~= "table" then t = {} end
	for k, v in pairs(defaults) do
		if type(t[k]) ~= type(v) and not (k == "range" and type(t[k]) == "string") then t[k] = v end
	end
	return t
end

function M:LoadSettings()
	MobMentalityDB = fill(MobMentalityDB, DEFAULTS)
	MobMentalityCharDB = fill(MobMentalityCharDB, CHAR_DEFAULTS)
	self.db, self.char = MobMentalityDB, MobMentalityCharDB
	if type(self.db.report) ~= "table" then self.db.report = {} end
end

---------------------------------------------------------------------------
-- Events and the update loop
---------------------------------------------------------------------------
local TICK = 0.2
local driver = CreateFrame("Frame")
M.driver = driver
local handlers = {}

function M:On(event, fn)
	handlers[event] = fn
	pcall(driver.RegisterEvent, driver, event) -- a client without this event just never sends it
end

driver:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn and (M.db or event == "ADDON_LOADED") then fn(M, ...) end
end)

local FAST = 0.03 -- following your cursor over the rows, and the pulse on loose mobs' plates
local elapsed, fast = 0, 0
driver:SetScript("OnUpdate", function(_, dt)
	if not M.db then return end
	elapsed, fast = elapsed + dt, fast + dt
	if elapsed >= TICK then
		elapsed, fast = 0, 0
		if not M.moving then -- (that shows sample rows)
			if M.db.enabled then M:Tick() end
			M:Draw()
		end
		M:UpdateHover()
		M:MarkPlates()
	elseif fast >= FAST then
		fast = 0
		if M:UpdateHover() then M:MarkPlates() end
		M:PulsePlates()
	end
end)

M:On("ADDON_LOADED", function(self, name)
	if name ~= ADDON then return end
	self:LoadSettings()
	self:BuildList()
end)
