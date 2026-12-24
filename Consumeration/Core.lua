-- Consumeration: raid consumable reminder for WoW: Forever.
-- Core: namespace, safe API wrappers, saved settings, events and the update loop.

local ADDON, ns = ...
local C = {}
ns.C = C
_G.Consumeration = C

local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
C.version = (GetMeta and GetMeta(ADDON, "Version")) or "1"
C.HUGE = 1e9
C.QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

---------------------------------------------------------------------------
-- Safe wrappers. Forever can refuse an API call or hand back a hidden
-- ("secret") value, mostly in combat; testing one raises an error.
---------------------------------------------------------------------------
local issecret = _G.issecretvalue or function() return false end
C.issecret = issecret

-- Returns all of fn's results, or nil if the call fails or its first result is hidden.
local function pass(ok, a, ...)
	if not ok or issecret(a) then return nil end
	return a, ...
end
local function safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	return pass(pcall(fn, ...))
end
C.safe = safe

-- Yes/no query with a fallback when the answer is unavailable.
function C.flag(fn, default, ...)
	local v = safe(fn, ...)
	if v == nil then return default end
	return v and true or false
end

-- Item and bag API that moved into C_ namespaces on newer clients.
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
local GetItemCount = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
local GetItemSpell = (C_Item and C_Item.GetItemSpell) or _G.GetItemSpell
local GetItemIcon = (C_Item and C_Item.GetItemIconByID) or _G.GetItemIcon
C.NumSlots = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
C.SlotItemID = (C_Container and C_Container.GetContainerItemID) or _G.GetContainerItemID
C.LAST_BAG = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or _G.NUM_BAG_SLOTS or 4

-- classID, subclassID of an item (nil when unknown).
function C.ItemClass(id)
	if not id then return nil end
	local _, _, _, _, _, classID, subclassID = safe(GetItemInfoInstant, id)
	return classID, subclassID
end

-- The spell an item casts when used (id, name), or nil.
function C.ItemSpell(id)
	if not id then return nil end
	local name, spellID = safe(GetItemSpell, id)
	return spellID, name
end

function C.ItemCached(id)
	return id ~= nil and safe(GetItemInfo, id) ~= nil
end

-- A loading screen can briefly make every bag look empty. Keep confirmed
-- counts through that gap, but accept a positive reading immediately.
local lastStock = {}
function C.Count(id)
	if not id then return 0 end
	local n = safe(GetItemCount, id)
	if n == nil or (n == 0 and (C.leavingWorld or (C.zoneReadyAt and GetTime() < C.zoneReadyAt))) then
		return lastStock[id] or 0
	end
	lastStock[id] = n
	return n
end

local names = {} -- names seen this session, for items the client has forgotten
function C.ItemName(id)
	if not id then return "?" end
	local name = safe(GetItemInfo, id)
	if not name and C_Item and C_Item.GetItemNameByID then name = safe(C_Item.GetItemNameByID, id) end
	if name then
		names[id] = name
		return name
	end
	if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
	return names[id] or (C.char and C.char.items and C.char.items[id] and C.char.items[id].name) or ("item " .. id)
end

function C.ItemIcon(id)
	if not id then return C.QUESTION_ICON end
	local icon = safe(GetItemIcon, id)
	if not icon then icon = select(5, safe(GetItemInfoInstant, id)) end
	return icon or C.QUESTION_ICON
end

function C.SpellName(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellName then
		local name = safe(C_Spell.GetSpellName, id)
		if name then return name end
	end
	return (safe(_G.GetSpellInfo, id))
end

-- Cast time of a spell in seconds (0 when instant), or nil when unknown.
function C.SpellCastTime(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, id)
		if ok and type(info) == "table" and not issecret(info.castTime) and type(info.castTime) == "number" then
			return info.castTime / 1000
		end
	end
	local _, _, _, castTime = safe(_G.GetSpellInfo, id)
	if type(castTime) == "number" then return castTime / 1000 end
	return nil
end

local function RawCooldown(id)
	if not id then return nil end
	local fn = (C_Item and C_Item.GetItemCooldown) or (C_Container and C_Container.GetItemCooldown) or _G.GetItemCooldown
	local start, dur = safe(fn, id)
	if start == nil or issecret(dur) or type(start) ~= "number" or type(dur) ~= "number" then return nil end
	return start, dur
end

-- Seconds until an item can be used again: 0 when ready, nil when the game won't say.
function C.ItemCooldown(id)
	local start, dur = RawCooldown(id)
	if not start then return nil end
	if start == 0 or dur <= 1.5 then return 0 end -- ready, or just the global cooldown
	return math.max(0, start + dur - GetTime())
end

-- The global cooldown an item is waiting on now (start, duration), or nil.
function C.ItemGap(id)
	local start, dur = RawCooldown(id)
	if start and start > 0 and dur > 0 and dur <= 1.5 and start + dur > GetTime() then return start, dur end
	return nil
end

function C.FmtShort(s)
	if not s or s >= C.HUGE then return "" end
	if s >= 3600 then return string.format("%dh", math.floor(s / 3600)) end
	if s >= 60 then return string.format("%dm", math.floor(s / 60)) end
	return string.format("%d", math.floor(s))
end

function C.FmtLong(s)
	if not s then return "?" end
	if s >= C.HUGE then return "no time limit" end
	s = math.floor(s)
	if s >= 3600 then return string.format("%dh %dm", math.floor(s / 3600), math.floor((s % 3600) / 60)) end
	if s >= 60 then return string.format("%dm %ds", math.floor(s / 60), s % 60) end
	return s .. "s"
end

-- Chat colors, the same everywhere: green = good, yellow = running low, orange = knocked off,
-- red = missing, gray = none left.
local PAINT = { green = "|cff33ff33", yellow = "|cffffd200", orange = "|cffff9933", red = "|cffff4040", gray = "|cff999999" }
function C.Paint(color, text) return PAINT[color] .. text .. "|r" end

function C:Print(msg, ...)
	msg = tostring(msg)
	if select("#", ...) > 0 then msg = msg:format(...) end
	DEFAULT_CHAT_FRAME:AddMessage("|cff66d9a6Consumeration|r: " .. msg)
end

-- Why a click did nothing: on screen, where the game puts its own ("Item is not ready yet"), not in
-- chat. The same one at most every couple of seconds.
function C:Notice(msg, r, g, b)
	self.noticed = self.noticed or {}
	local now = GetTime()
	if now - (self.noticed[msg] or -10) < 2 then return end
	self.noticed[msg] = now
	local ui = _G.UIErrorsFrame
	if ui and ui.AddMessage then pcall(ui.AddMessage, ui, msg, r or 1, g or 0.25, b or 0.25) end
end

---------------------------------------------------------------------------
-- Chat links: shift-click an item while you're typing puts its link in, as everywhere in the game.
---------------------------------------------------------------------------
-- The chat box you're typing in, or nil.
function C.ChatBox()
	return safe(_G.ChatEdit_GetActiveWindow or (ChatFrameUtil and ChatFrameUtil.GetActiveWindow))
end

-- This click is the game's "link in chat" click (shift, unless you've changed it).
function C.LinkClick()
	if type(_G.IsModifiedClick) == "function" then return C.flag(IsModifiedClick, false, "CHATLINK") end
	return C.flag(IsShiftKeyDown, false)
end

-- Puts an item's link in the chat box you're typing in. True if it went in.
function C.LinkInChat(id)
	if not id then return false end
	local _, link = safe(GetItemInfo, id)
	if not link then return false end
	return safe(_G.ChatEdit_InsertLink or (ChatFrameUtil and ChatFrameUtil.InsertLink), link) and true or false
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local DEFAULTS = {
	point = "CENTER", relPoint = "CENTER", x = 0, y = -260, scale = 1,
	locked = false,     -- locked: shift-drag doesn't move the bar (/cons lock)
	show = "always",    -- always | raid | group | never: when the bar shows (never: just its icon)
	warn = 5,           -- minutes: less than this left counts as running out (a click refreshes it)
	minDuration = 5,    -- minutes: items with shorter buffs aren't offered for elixir slots (potions have their own)
	chat = true,        -- chat reminders: wore off, knocked off, back from the dead, entering a raid, ready check
	sound = true,       -- sound on a ready check when something is missing
}
local CHAR_DEFAULTS = {
	slots = {},     -- slots[key] = { item, buff (picked by you, or nil: the item's own), at }: what you put in each slot
	items = {},     -- items[id] = { cat, name, manual, at }: items you've put in a slot
	elixirs = 2,    -- how many elixir slots (1-5)
	potions = 1,    -- how many potion slots (1-5)
	schema = 2,
}

local function fill(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			fill(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
local handlers = {}

-- Returns false when the client doesn't have the event.
function C:On(event, fn, unit)
	handlers[event] = handlers[event] or {}
	table.insert(handlers[event], fn)
	local ok
	if unit then
		ok = pcall(events.RegisterUnitEvent, events, event, unit)
	else
		ok = pcall(events.RegisterEvent, events, event)
	end
	return ok
end

events:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then return end
	for _, fn in ipairs(list) do
		local ok, err = pcall(fn, C, ...)
		if not ok then geterrorhandler()(err) end
	end
end)

-- Re-check soon (a few times a second at most).
function C:MarkDirty() self.dirty = true end

local errors = 0
function C:Tick()
	local now = GetTime()
	local since = now - (self.lastEval or 0)
	if (self.dirty and since > 0.2) or since >= 1 then
		self.dirty = false
		self.lastEval = now
		local ok, err = pcall(self.Evaluate, self)
		if not ok then
			errors = errors + 1
			if errors <= 3 then geterrorhandler()(err) end
		end
	end
end

C:On("ADDON_LOADED", function(self, name)
	if name ~= ADDON then return end
	ConsumerationDB = ConsumerationDB or {}
	ConsumerationCharDB = ConsumerationCharDB or {}
	local db, char = ConsumerationDB, ConsumerationCharDB
	-- left by earlier versions
	db.clicks18, db.manual111, db.knocks, char.potions110 = nil, nil, nil, nil
	if (db.schema or 1) < 2 then
		-- 1.0 hid the bar unless something was missing in a raid; it's a full bar now.
		db.show = "always"
		if (db.point or "CENTER") == "CENTER" and (db.x or 0) == 0 and (db.y or -180) == -180 then db.y = nil end
		db.schema = 2
	end
	local old = (char.schema or 1) < 2 and char.slots or nil
	if old then
		char.slots = {}
		char.schema = 2
	end
	if char.presets then
		-- 1.7.0 had presets: back to the Default one's slots if you'd switched away from it.
		local d = char.preset and char.preset ~= "Default" and char.presets.Default
		if d and d.slots then char.slots, char.elixirs, char.order = d.slots, d.elixirs or 2, d.order end
		char.presets, char.preset = nil, nil
	end
	fill(db, DEFAULTS)
	fill(char, CHAR_DEFAULTS)
	self.db = db
	self.char = char
	if old and self.MigrateV1 then self:MigrateV1(old) end
end)

C:On("PLAYER_LOGIN", function(self)
	if self.InitTracker then self:InitTracker() end
	if self.InitUI then self:InitUI() end
	self.ticker = C_Timer.NewTicker(0.25, function() self:Tick() end)
end)
