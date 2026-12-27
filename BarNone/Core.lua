-- Bar None: hotkeys for spells without the action bar, for WoW: Forever.
-- Core: namespace, safe API reads, saved settings and events.

local ADDON, ns = ...
local B = {}
ns.B = B
_G.BarNone = B

local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
B.version = (GetMeta and GetMeta(ADDON, "Version")) or "0"

-- Forever can refuse a call or hand back a hidden ("secret") value; testing one raises an error.
local issecret = _G.issecretvalue or function() return false end
B.issecret = issecret

-- All of fn's results, or nil if the call fails or its first result is hidden.
local function pass(ok, a, ...)
	if not ok or issecret(a) then return nil end
	return a, ...
end
function B.safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	return pass(pcall(fn, ...))
end

function B:Print(fmt, ...)
	local text = select("#", ...) > 0 and string.format(fmt, ...) or fmt
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd060Bar None|r: " .. text)
end

function B.Value(v) return "|cffffffff" .. tostring(v) .. "|r" end

local frame = CreateFrame("Frame")
B.eventFrame = frame
local handlers = {}
function B:On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		pcall(frame.RegisterEvent, frame, event)
	end
	table.insert(handlers[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event] or {}) do fn(B, ...) end
end)

-- BarNoneDB.orders[kind] = who that kind of spell goes to, when you've changed it (all characters)
-- BarNoneCharDB.binds = { { key, spell, id, kind, rank, order }, ... }, in the order you added them
B:On("ADDON_LOADED", function(self, name)
	if name ~= ADDON then return end
	if type(BarNoneDB) ~= "table" then BarNoneDB = {} end
	if type(BarNoneCharDB) ~= "table" then BarNoneCharDB = {} end
	self.db, self.char = BarNoneDB, BarNoneCharDB
	if type(self.db.orders) ~= "table" then self.db.orders = {} end
	if type(self.char.binds) ~= "table" then self.char.binds = {} end
	if self.char.enabled == nil then self.char.enabled = true end
	for i = #self.char.binds, 1, -1 do
		local b = self.char.binds[i]
		if type(b) ~= "table" or type(b.key) ~= "string" or type(b.spell) ~= "string" or not self.KIND[b.kind] then
			table.remove(self.char.binds, i)
		end
	end
	-- Early enough that a /reload in the middle of a fight still gets your keys back
	self:Apply()
end)
