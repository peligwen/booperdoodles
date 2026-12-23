-- PallyProof: one-button paladin prep for WoW: Forever.
-- Core: namespace, saved settings, safe API wrappers, group roster, events.

local ADDON, ns = ...
local PP = {}
ns.PP = PP
_G.PallyProof = PP

PP.version = ((C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata)(ADDON, "Version") or "1"

-- PallyPower's class slots (Forever layout: Shaman in slot 9, no pet column).
PP.CLASS_TOKENS = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" }
PP.CLASS_IDS = {}
for i, token in ipairs(PP.CLASS_TOKENS) do PP.CLASS_IDS[token] = i end
PP.MAX_CLASSES = #PP.CLASS_TOKENS
PP.CLASS_SHORT = { "War", "Rog", "Pri", "Dru", "Pal", "Hun", "Mag", "Lck", "Sha" }
PP.CLASS_ICONS = {
	"Interface\\Icons\\ClassIcon_Warrior", "Interface\\Icons\\ClassIcon_Rogue", "Interface\\Icons\\ClassIcon_Priest",
	"Interface\\Icons\\ClassIcon_Druid", "Interface\\Icons\\ClassIcon_Paladin", "Interface\\Icons\\ClassIcon_Hunter",
	"Interface\\Icons\\ClassIcon_Mage", "Interface\\Icons\\ClassIcon_Warlock", "Interface\\Icons\\ClassIcon_Shaman",
}

---------------------------------------------------------------------------
-- Safe wrappers. Forever can refuse an API call or hand back a hidden
-- ("secret") value, especially in combat; testing one raises an error.
---------------------------------------------------------------------------
local issecret = _G.issecretvalue or function() return false end
PP.issecret = issecret

-- Returns all of fn's results, or nil if the call fails or its first result is hidden.
local function pass(ok, a, ...)
	if not ok or issecret(a) then return nil end
	return a, ...
end
local function safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	return pass(pcall(fn, ...))
end
PP.safe = safe

-- Boolean query with a fallback when the answer is unavailable.
local function flag(fn, default, ...)
	local v = safe(fn, ...)
	if v == nil then return default end
	return v and true or false
end
PP.flag = flag

function PP:Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7PallyProof|r: " .. tostring(msg))
end

function PP:Now() return GetTime() end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local DEFAULTS = {
	hud = { point = "CENTER", x = 0, y = -200, locked = false, hidden = false, scale = 1 },
	threshold = 10,      -- minutes: re-bless anyone with less than this left
	role = "auto",       -- auto | tank | notank  (decides Righteous Fury)
	readySound = true,
	freeAssign = false,  -- let other paladins change your assignments
	specs = true,        -- shamans, druids and paladins get the blessings their spec wants
}
local CHAR_DEFAULTS = {
	assign = {},   -- assign[paladin][classID] = blessing   (PallyPower class assignments)
	personal = {}, -- personal[paladin][classID][player] = blessing (PallyPower NASSIGN)
	aura = {},     -- aura[paladin] = aura index
	judge = {},    -- judge[paladin] = judgement role
	greater = "auto", -- Greater Blessings: auto (on with Reagent Economy) | on | off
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
-- Names. Forever characters have surnames ("First Last"); PallyPower keys
-- everyone by GetUnitName(unit, true), so PallyProof does the same.
---------------------------------------------------------------------------
function PP:UnitFullName(unit)
	return safe(GetUnitName, unit, true) or safe(UnitName, unit)
end

-- Same rules as PallyPower's RemoveRealmName, so both addons agree on names.
function PP:NormalizeName(name)
	if type(name) ~= "string" or name == "" then return nil end
	if name == safe(UnitName, "player") then return self.player end
	local base, realm = strsplit("-", name, 2)
	if realm and realm ~= "" and realm ~= self.realm then return name end
	return base
end

-- Character names cannot contain "_", so PallyPower sends spaces as "_".
function PP.Wire(name) return (name:gsub(" ", "_")) end
function PP.Unwire(name) return (name:gsub("_", " ")) end

---------------------------------------------------------------------------
-- Roster
---------------------------------------------------------------------------
PP.roster = {}   -- list of { unit, name, class, classID, rank, raidRole, isMe }
PP.byName = {}
PP.leaders = {}
PP.pallys = {}   -- pallys[name] = what that paladin's addon told us (ranks, freeassign, addon)

function PP:UpdateRoster()
	wipe(self.roster)
	wipe(self.byName)
	self.byUnit = {}
	wipe(self.leaders)
	self.player = self:UnitFullName("player") or self.player
	local inRaid = IsInRaid()
	local units = {}
	if inRaid then
		for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
	else
		units[1] = "player"
		for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
	end
	-- PallyPower ignores leader rank in instance (queued) groups; match it.
	local queued = IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance()
	for index, unit in ipairs(units) do
		if flag(UnitExists, false, unit) then
			local name = self:UnitFullName(unit)
			local _, class = safe(UnitClass, unit)
			if name and class then
				local entry = { unit = unit, name = name, class = class, classID = self.CLASS_IDS[class] }
				entry.isMe = flag(UnitIsUnit, false, unit, "player")
				if inRaid then
					local _, rank, _, _, _, _, _, _, _, raidRole = safe(GetRaidRosterInfo, index)
					entry.rank = rank or 0
					entry.raidRole = raidRole
				else
					entry.rank = flag(UnitIsGroupLeader, false, unit) and 2 or 0
				end
				if entry.isMe then
					entry.name = self.player
				end
				if entry.rank > 0 and not queued then self.leaders[entry.name] = true end
				self.roster[#self.roster + 1] = entry
				self.byName[entry.name] = entry
				self.byUnit[unit] = entry
				if entry.isMe then self.byUnit.player = entry end
			end
		end
	end
	self:MarkDirty()
end

function PP:InGroup() return IsInGroup() end
function PP:IsLeader(name) return self.leaders[name or self.player] == true end

function PP:GetMe()
	return self.byName[self.player]
end

-- Who may change this paladin's assignments from this client.
function PP:CanControl(name)
	if not name then return false end
	if name == self.player or not IsInGroup() then return true end
	if self:IsLeader(self.player) then return true end
	local info = self.pallys[name]
	return info ~= nil and info.freeassign == true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
PP.eventFrame = events
local handlers = {}

-- Returns false when the client doesn't have the event (some only exist on some clients).
function PP:On(event, fn, unit)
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
		local ok, err = pcall(fn, PP, ...)
		if not ok then geterrorhandler()(err) end
	end
end)

-- Re-evaluate soon, at most a few times a second.
function PP:MarkDirty()
	self.dirty, self.planDirty = true, true
end

function PP:InvalidateBlessings()
	self.blessingClasses = nil
	for _, entry in ipairs(self.roster) do entry.blessingRead = nil end
	self.dirty = true
end

function PP:InvalidateMember(entry)
	entry.blessingRead = nil
	local group = self.blessingClasses and self.blessingClasses.classes[entry.classID or 0]
	if group then group.result = nil end
end

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ZONE_CHANGED_NEW_AREA",
	"PLAYER_ENTERING_WORLD", "ENCOUNTER_START", "ENCOUNTER_END" }) do
	PP:On(event, PP.InvalidateBlessings)
end

PP:On("ADDON_LOADED", function(self, name)
	if name ~= ADDON then return end
	PallyProofDB = PallyProofDB or {}
	PallyProofCharDB = PallyProofCharDB or {}
	fill(PallyProofDB, DEFAULTS)
	fill(PallyProofCharDB, CHAR_DEFAULTS)
	self.db = PallyProofDB
	self.char = PallyProofCharDB
end)

PP:On("PLAYER_LOGIN", function(self)
	self.realm = safe(GetNormalizedRealmName) or ""
	self.player = self:UnitFullName("player")
	local _, class = safe(UnitClass, "player")
	self.isPaladin = (class == "PALADIN")
	self:UpdateRoster()
	if self.InitComm then self:InitComm() end
	if self.isPaladin and self.InitHUD then self:InitHUD() end
	if self.isPaladin then self.ticker = C_Timer.NewTicker(0.25, function() self:Tick() end) end
	self:Print("loaded. Bind a key under Key Bindings > AddOns > PallyProof, or click the icon. /proof for options.")
end)

PP:On("PLAYER_ENTERING_WORLD", function(self)
	self.realm = safe(GetNormalizedRealmName) or self.realm
	self.player = self:UnitFullName("player") or self.player
	self:UpdateRoster()
end)

PP:On("GROUP_ROSTER_UPDATE", function(self) self:UpdateRoster() end)
PP:On("PLAYER_ROLES_ASSIGNED", function(self) self:UpdateRoster() end)
local function changedUnit(self, unit)
	if not self.isPaladin or issecret(unit) then return end
	local entry = self.byUnit and self.byUnit[unit]
	if entry then
		self:InvalidateMember(entry)
		if entry.class == "DRUID" and not self:MemberTree(entry) then self.planDirty = true end
	end
	if unit == "player" or unit == "target" or (entry and not InCombatLockdown()) then self.dirty = true end
end
for _, event in ipairs({ "UNIT_AURA", "UNIT_CONNECTION", "UNIT_FLAGS", "UNIT_LEVEL", "UNIT_PHASE" }) do
	PP:On(event, changedUnit)
end
PP:On("UNIT_HEALTH", function(self, unit)
	if not self.isPaladin or issecret(unit) or InCombatLockdown() then return end
	local entry = self.byUnit and self.byUnit[unit]
	if entry and (not entry.blessingRead or flag(UnitIsDeadOrGhost, false, unit)) then changedUnit(self, unit) end
end)
PP:On("SPELLS_CHANGED", function(self)
	if self.ResetSpellCache then self:ResetSpellCache() end
	self:MarkDirty()
end)
PP:On("PLAYER_TARGET_CHANGED", function(self) self.dirty = true end)

function PP:Tick(force)
	local now = GetTime()
	local wait = InCombatLockdown() and 0.5 or 2
	if force or (self.dirty and now - (self.lastEval or 0) > 0.25) or now - (self.lastEval or 0) > wait then
		self.dirty = false
		self.lastEval = now
		if self.Evaluate then
			local ok, err = pcall(self.Evaluate, self, not force)
			if not ok then geterrorhandler()(err) end
		end
		if self.UpdateHUD then self:UpdateHUD() end
		if self.RefreshWindow and (force or self.windowPlan ~= self.plan or self.planDirty) then
			self:RefreshWindow()
			self.windowPlan = self.plan
		end
	elseif self.SealTick and self:SealTick(now) and self.UpdateHUD then
		self:UpdateHUD() -- seal countdown between full scans
	end
end
