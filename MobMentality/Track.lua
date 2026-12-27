-- Mob Mentality: which enemies are in the fight, who each is on, and how far away it is.

local _, ns = ...
local M = ns.M
local read, flag, issecret = M.read, M.flag, M.issecret

local LOST_FOR = 10        -- "last seen" rows for a mob we'd recognise if it came back
local LOST_UNKNOWN_FOR = 4 -- ... and for one we wouldn't (its identity is hidden)
local DEAD_FOR = 1.5
local QUIET_FOR = 2        -- in combat but on nobody's threat table: keep the row this long
local RF_ID = 25780        -- Righteous Fury

local plates = {}   -- [nameplate unit] = record
local extras = {}   -- ["target", "boss1", ...] = record, for mobs without a nameplate
local rows = {}     -- entries in the order they joined
local topPlate = 0  -- highest nameplate number seen
local tick, joined = 0, 0
M.plates, M.rows = plates, rows

---------------------------------------------------------------------------
-- Your group
---------------------------------------------------------------------------
local members = {}  -- { unit, name, tank, pet, mine }, players first
M.members = members

local function PlainName(unit)
	local name = read(nil, UnitName, unit)
	return type(name) == "string" and name or nil
end

local function IsTankUnit(unit)
	return read(nil, UnitGroupRolesAssigned, unit) == "TANK"
		or flag(_G.GetPartyAssignment, false, "MAINTANK", unit)
end

function M:UpdateGroup()
	wipe(members)
	local function add(unit, pet, mine)
		if not flag(UnitExists, false, unit) then return end
		members[#members + 1] = {
			unit = unit, name = PlainName(unit), pet = pet, mine = mine,
			tank = not pet and unit ~= "player" and IsTankUnit(unit),
		}
	end
	add("player", false, true)
	local raid = flag(IsInRaid, false)
	local count = raid and 40 or 4
	local who, whosPet = raid and "raid" or "party", raid and "raidpet" or "partypet"
	for i = 1, count do
		-- You're one of the raid units too
		if not raid or not flag(UnitIsUnit, false, who .. i, "player") then add(who .. i, false, false) end
	end
	add("pet", true, true)
	for i = 1, count do
		if not raid or not flag(UnitIsUnit, false, whosPet .. i, "pet") then add(whosPet .. i, true, false) end
	end
	self.groupTank = false
	for _, m in ipairs(members) do
		if m.tank then self.groupTank = true end
	end
	self.grouped = flag(IsInGroup, false)
end

-- Forever hides your buffs in combat, and can start to just before the fight does. It may then say
-- "no such buff" rather than "hidden", so only believe it while buffs aren't being withheld.
local fury = false
local function ReadFury()
	local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
	if type(get) ~= "function" or flag(InCombatLockdown, true) then return end
	if C_Secrets and flag(C_Secrets.ShouldAurasBeSecret, false) then return end
	local ok, aura = pcall(get, RF_ID)
	if ok and not issecret(aura) then fury = aura ~= nil end
end

local TANK_FORMS = { [5] = true, [8] = true, [18] = true } -- Bear, Dire Bear, Defensive Stance
-- Are you the tank, and what says so.
function M:AmTank()
	local setting = self.char.role
	if setting ~= "auto" then return setting == "tank", "your setting" end
	local role = read(nil, UnitGroupRolesAssigned, "player")
	if role == "TANK" then return true, "group role" end
	if role == "HEALER" or role == "DAMAGER" then return false, "group role" end
	if flag(_G.GetPartyAssignment, false, "MAINTANK", "player") then return true, "main tank" end
	local form = read(nil, _G.GetShapeshiftFormID)
	if form and TANK_FORMS[form] then return true, "stance or form" end
	if fury then return true, "Righteous Fury" end
	local PP = _G.PallyProof -- if it's installed, it knows your spec
	if type(PP) == "table" and PP.isPaladin and flag(PP.IsTank, false, PP) then return true, "PallyProof" end
	return false, "nothing says you are"
end

---------------------------------------------------------------------------
-- Range: the harmful spells in your spellbook, one per distinct range, nearest
-- first. In range of the nearest one that works on this mob is "near", of a longer one "mid", of
-- none "far". Some spells never work on some mobs (Exorcism on a beast) and don't count either way.
---------------------------------------------------------------------------
local reachSpells
function M:ForgetSpells() reachSpells = nil end

local function SpellRange(spell)
	local get = C_Spell and C_Spell.GetSpellInfo
	if type(get) ~= "function" then return nil end
	local ok, info = pcall(get, spell)
	if not ok or type(info) ~= "table" then return nil end
	local range = info.maxRange
	if issecret(range) or type(range) ~= "number" or range <= 0 then return nil end
	return range
end

local function ScanSpells()
	local byRange, list = {}, {}
	local book = C_SpellBook
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
	for line = 1, book and read(nil, book.GetNumSpellBookSkillLines) or 0 do
		local info = read(nil, book.GetSpellBookSkillLineInfo, line)
		if type(info) == "table" and not info.offSpecID then
			local first = info.itemIndexOffset or 0
			for slot = first + 1, first + (info.numSpellBookItems or 0) do
				local item = read(nil, book.GetSpellBookItemInfo, slot, bank)
				local id = type(item) == "table" and not item.isPassive and (item.spellID or item.actionID)
				if id and flag(C_Spell and C_Spell.IsSpellHarmful, false, id)
					and (not (_G.IsPlayerSpell) or flag(_G.IsPlayerSpell, true, id)) then
					local range = SpellRange(id)
					if range and not byRange[range] then
						byRange[range] = id
						list[#list + 1] = range
					end
				end
			end
		end
	end
	table.sort(list)
	local spells = {}
	for i, range in ipairs(list) do spells[i] = byRange[range] end
	return spells
end

-- What decides the dimming, for /mobs report.
function M:ReachText()
	if self.char.range then return self.char.range end
	if not reachSpells then reachSpells = ScanSpells() end
	local parts = {}
	for i, id in ipairs(reachSpells) do
		local ok, info = pcall(C_Spell.GetSpellInfo, id)
		parts[i] = string.format("%s (%d yd)", ok and info and info.name or id, SpellRange(id) or 0)
	end
	return #parts > 0 and table.concat(parts, ", ") or "no spells found"
end

-- "near", "mid", "far", or nil when the game can't say.
function M:Reach(unit)
	local check = C_Spell and C_Spell.IsSpellInRange
	if self.char.range then
		local v = read("range", check, self.char.range, unit)
		if v == nil then return nil end
		return v and "near" or "far"
	end
	if not reachSpells then reachSpells = ScanSpells() end
	local answered = false
	for _, spell in ipairs(reachSpells) do
		local v = read("range", check, spell, unit)
		if v == true then return answered and "mid" or "near" end
		if v == false then answered = true end
	end
	return answered and "far" or nil
end

---------------------------------------------------------------------------
-- Threat
---------------------------------------------------------------------------
-- Whose threat table is this mob's? Returns: anyone on it, the member it's on,
-- your own status, and whether any answer was hidden.
local function ReadThreat(unit, last)
	local any, holder, mine, hidden = false, nil, nil, false
	local function ask(m)
		local status, secret = read("threat", UnitThreatSituation, m.unit, unit)
		if secret then hidden = true end
		if type(status) ~= "number" then return end
		any = true
		if m.unit == "player" then mine = status end
		if status >= 2 then holder = m end
	end
	local you = members[1]
	if you then ask(you) end
	-- Whoever had it a moment ago most likely still does.
	if not holder and last and last ~= you then ask(last) end
	if not holder then
		for i = 2, #members do
			if members[i] ~= last then
				ask(members[i])
				if holder then break end
			end
		end
	end
	return any, holder, mine, hidden
end

-- What a row should say:
--   safe      you're the tank and hold it          slip     ... but someone is catching up
--   loose     it's on someone who isn't a tank     onyou    it's on you and you're not a tank
--   careful   you're about to pull it off the tank held     it's where it should be
--   unknown   the game won't say
function M:Judge(holder, mine, unit)
	if not holder then return "unknown" end
	local tank = self.amTank
	if holder.unit == "player" then
		if not tank then return self.grouped and "onyou" or "held" end
		if mine == 2 then return "slip" end
		if self.grouped then
			local lead = read("lead", _G.UnitThreatLeadSituation, "player", unit)
			if type(lead) == "number" and lead >= 2 then return "slip" end
		end
		return "safe"
	end
	if holder.tank then return (not tank and mine == 1) and "careful" or "held" end
	if tank then return "loose" end
	if holder.pet and not self.groupTank then return "held" end -- a pet doing the tanking
	return self.groupTank and "loose" or "held"
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function Remove(entry)
	entry.gone = true
	for i = #rows, 1, -1 do
		if rows[i] == entry then table.remove(rows, i) end
	end
end

local function FindByGUID(guid)
	if not guid then return nil end
	for _, e in ipairs(rows) do
		if e.guid == guid and not e.dead then return e end
	end
end

local function ReadGUID(unit)
	local guid = read("guid", UnitGUID, unit)
	return type(guid) == "string" and guid or nil
end

-- true, false, or nil when the game won't tell the two apart.
local function SameUnit(a, guidA, b, guidB)
	if guidA and guidB then return guidA == guidB end
	local same = read(nil, UnitIsUnit, a, b)
	if same == nil then return nil end
	return same and true or false
end

-- One look at one enemy: update its row, add one if it has just joined, or drop it.
local function Consider(self, unit, rec, boss)
	if not flag(UnitExists, false, unit) or not flag(UnitCanAttack, false, "player", unit) then return end
	local now = GetTime()
	if not rec.guid then rec.guid = ReadGUID(unit) end
	local e = rec.entry
	if e and e.gone then e = nil end
	e = e or FindByGUID(rec.guid)
	rec.entry = e
	if flag(UnitIsDead, false, unit) then
		if e then
			e.dead = e.dead or now
			e.seen = tick
		end
		return
	end
	local combat, combatHidden = read("combat", UnitAffectingCombat, unit)
	if not combat and not combatHidden then -- it reset, or was never in the fight
		if e then Remove(e) rec.entry = nil end
		return
	end
	local any, holder, mine, hidden = ReadThreat(unit, e and e.holder)
	if any or boss or (hidden and combat) then
		if not e then
			joined = joined + 1
			e = { joined = joined }
			rows[#rows + 1] = e
			rec.entry = e
		end
		e.engagedAt = now
	elseif not e then
		return -- someone else's fight
	elseif now - e.engagedAt > QUIET_FOR then
		Remove(e)
		rec.entry = nil
		return
	end
	e.unit, e.guid, e.seen, e.lost, e.dead = unit, rec.guid, tick, nil, nil
	local ok, name = pcall(UnitName, unit) -- may be hidden: only ever handed to the row to draw
	if ok then
		e.name = name
		M.Tally("name", issecret(name) and "hidden" or "ok")
	end
	e.holder, e.mine = holder, mine
	e.state = self:Judge(holder, mine, unit)
	e.reach = self:Reach(unit)
	M.Tally("tags", e.state)
	M.Tally("distance", e.reach or "none")
	e.isTarget = flag(UnitIsUnit, false, "target", unit)
end

-- Bosses and targets usually have a nameplate already. If the game won't say
-- whether they're the same mob, leave them out: a missing row beats a double one.
local function Covered(unit, guid, looked)
	for _, r in ipairs(looked) do
		if SameUnit(unit, guid, r.unit, r.guid) ~= false then return true end
	end
	return false
end

local function ConsiderExtra(self, unit, looked, boss)
	if not flag(UnitExists, false, unit) then extras[unit] = nil return end
	local guid = ReadGUID(unit)
	local compound = unit ~= "target" and not boss
	if (compound and not guid) or Covered(unit, guid, looked) then extras[unit] = nil return end
	local rec = extras[unit]
	if not rec or (rec.guid and guid and rec.guid ~= guid) then
		rec = { unit = unit }
		extras[unit] = rec
	end
	rec.guid = guid
	looked[#looked + 1] = rec
	Consider(self, unit, rec, boss)
end

function M:Tick()
	tick = tick + 1
	local now = GetTime()
	self.amTank = self:AmTank()
	local looked = {}
	for i = 1, topPlate do
		local rec = plates["nameplate" .. i]
		if rec then
			Consider(self, rec.unit, rec, false)
			looked[#looked + 1] = rec
		end
	end
	ConsiderExtra(self, "target", looked, false)
	for i = 1, 8 do ConsiderExtra(self, "boss" .. i, looked, true) end
	for i = 2, #members do
		local m = members[i]
		if not m.pet then ConsiderExtra(self, m.unit .. "target", looked, false) end
	end

	local live = false
	for i = #rows, 1, -1 do
		local e = rows[i]
		if e.seen ~= tick then
			e.isTarget = false
			if not e.dead and not e.lost then e.lost = now end
		end
		if e.dead and now - e.dead > DEAD_FOR then
			Remove(e)
		elseif e.lost and now - e.lost > (e.guid and LOST_FOR or LOST_UNKNOWN_FOR) then
			Remove(e)
		elseif not e.dead and not e.lost then
			live = true
		end
	end
	-- The fight is over: nothing left to remember.
	if not live and not flag(InCombatLockdown, false) then
		for i = #rows, 1, -1 do
			if rows[i].lost then Remove(rows[i]) end
		end
	end
end

local PRIORITY = { loose = 1, onyou = 1, slip = 2, careful = 2 }
local function weight(e)
	if e.dead or e.lost then return 9 end
	return PRIORITY[e.state] or 5
end

-- The rows in display order, and how many are loose.
function M:Sorted()
	local list, loose = {}, 0
	for i, e in ipairs(rows) do
		list[i] = e
		if e.state == "loose" and not e.dead and not e.lost then loose = loose + 1 end
	end
	local bySafety = self.db.sort
	table.sort(list, function(a, b)
		local wa, wb = weight(a), weight(b)
		if not bySafety then wa, wb = wa == 9 and 9 or 0, wb == 9 and 9 or 0 end
		if wa ~= wb then return wa < wb end
		return a.joined < b.joined
	end)
	return list, loose
end

function M:ClearRows()
	for i = #rows, 1, -1 do Remove(rows[i]) end
	wipe(extras)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function PlateAdded(unit)
	if type(unit) ~= "string" or issecret(unit) then return end
	local n = tonumber(unit:match("^nameplate(%d+)$"))
	if not n then return end
	if n > topPlate then topPlate = n end
	local rec = { unit = unit }
	plates[unit] = rec
	-- Your target just came back into view: keep its row.
	local t = extras.target
	if t and t.entry and not t.entry.gone and flag(UnitIsUnit, false, "target", unit) then
		rec.entry = t.entry
		extras.target = nil
	end
end

M:On("NAME_PLATE_UNIT_ADDED", function(_, unit) PlateAdded(unit) end)

M:On("NAME_PLATE_UNIT_REMOVED", function(_, unit)
	if issecret(unit) then return end
	local rec = plates[unit]
	plates[unit] = nil
	M:UnmarkPlate(unit) -- the game is about to reuse this plate for another mob
	local e = rec and rec.entry
	if not e or e.gone then return end
	if flag(UnitIsDead, false, unit) then
		e.dead = e.dead or GetTime()
	elseif e.isTarget and flag(UnitExists, false, "target") then
		extras.target = { unit = "target", guid = rec.guid, entry = e } -- still your target, just out of view
	end
end)

M:On("PLAYER_TARGET_CHANGED", function() extras.target = nil end)

M:On("UNIT_DIED", function(_, guid)
	if issecret(guid) or type(guid) ~= "string" then return end
	local e = FindByGUID(guid)
	if e then e.dead = GetTime() end
end)

local function Regroup(self) self:UpdateGroup() end
M:On("GROUP_ROSTER_UPDATE", Regroup)
M:On("PLAYER_ROLES_ASSIGNED", Regroup)
M:On("UNIT_PET", Regroup)
M:On("SPELLS_CHANGED", M.ForgetSpells)
M:On("UNIT_AURA", function(_, unit)
	if not issecret(unit) and unit == "player" then ReadFury() end
end)

M:On("PLAYER_ENTERING_WORLD", function(self)
	self:UpdatePlace()
	self:UpdateGroup()
	self:ForgetSpells()
	ReadFury()
	self:ClearRows()
	wipe(plates)
	self:MarkPlates()
	topPlate = 0
	for i = 1, 40 do -- after a /reload the nameplates are already up
		if flag(UnitExists, false, "nameplate" .. i) then PlateAdded("nameplate" .. i) end
	end
end)
