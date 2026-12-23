-- PallyProof: reading buffs and debuffs.
-- Forever hides aura data from addons in combat and hides other players' auras in battlegrounds.
-- Everything here is protected: a hidden aura reports "hidden" instead of raising an error.

local _, ns = ...
local PP = ns.PP
local safe, issecret = PP.safe, PP.issecret

local MAX_AURAS = 40
local HUGE = 1e9

-- True while the client withholds aura data from addons (combat, boss encounters, PvP).
-- It may then return nothing at all rather than an error, so an empty list proves nothing.
function PP:AurasRestricted()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		return safe(C_Secrets.ShouldAurasBeSecret) == true
	end
	return false
end

-- Returns list, hidden, readable.
--   list[name] = { remaining = seconds (HUGE when permanent or unreadable), duration, mine = true/false/nil }
--   hidden = true when the client withheld (or may have withheld) some or all of the unit's auras.
--   readable = how many auras could be read.
function PP:ReadAuras(unit, filter)
	local list, hidden, readable = {}, self:AurasRestricted(), 0
	local now = GetTime()
	local function add(name, exp, dur, src)
		if issecret(exp) or type(exp) ~= "number" then exp = nil end
		if issecret(dur) or type(dur) ~= "number" then dur = nil end
		local remaining = HUGE
		if exp and exp > 0 then remaining = exp - now end
		local mine
		if not issecret(src) and src ~= nil then
			mine = PP.flag(UnitIsUnit, src == "player", src, "player")
		end
		local best = list[name]
		if not best then best = {}; list[name] = best end
		if not best.remaining or remaining > best.remaining then
			best.remaining, best.duration, best.mine = remaining, dur, mine
		end
		-- A longer effect from another paladin must not replace our timer.
		if mine and (not best.own or remaining > best.own.remaining) then
			best.own = { remaining = remaining, duration = dur, mine = true }
		end
	end
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, MAX_AURAS do
			local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
			if not ok or issecret(data) then hidden = true break end
			if not data then break end
			local name = data.name
			if name == nil or issecret(name) then
				hidden = true
			else
				readable = readable + 1
				add(name, data.expirationTime, data.duration, data.sourceUnit)
			end
		end
	elseif _G.UnitAura then
		for i = 1, MAX_AURAS do
			local ok, name, _, _, _, dur, exp, src = pcall(_G.UnitAura, unit, i, filter)
			if not ok then hidden = true break end
			if not name then break end
			if issecret(name) then
				hidden = true
			else
				readable = readable + 1
				add(name, exp, dur, src)
			end
		end
	else
		hidden = true
	end
	return list, hidden, readable
end

-- Your active paladin aura. Paladin auras sit on the stance bar on Classic-based clients;
-- if they do not, fall back to the buff list (an aura you cast is a buff you are the source of).
function PP:ActiveAura(buffs)
	local n = safe(GetNumShapeshiftForms) or 0
	for i = 1, n do
		local _, active, _, spellID = safe(GetShapeshiftFormInfo, i)
		if active and spellID then
			local name = self:SpellInfo(spellID)
			for a = 1, self.MAX_AURAS do
				if name and name == self:AuraName(a) then return a end
			end
		end
	end
	if buffs then
		for a = 1, self.MAX_AURAS do
			local info = buffs[self:AuraName(a) or ""]
			if info and info.mine ~= false then return a end
			if info and info.own then return a end
		end
	end
	return nil
end

-- The seal you have up (key, remaining, duration) from a buff list, or nil.
-- prefer: the seal you want, checked first in case two show at once.
function PP:ActiveSeal(buffs, prefer)
	if prefer and self.SEALS[prefer] then
		local name = self:SealName(prefer)
		local info = name and buffs[name]
		if info then return prefer, info.remaining, info.duration end
	end
	for _, key in ipairs(self.SEAL_CYCLE) do
		local name = self.SEALS[key] and self:SealName(key)
		local info = name and buffs[name]
		if info then return key, info.remaining, info.duration end
	end
	return nil
end

PP.HUGE = HUGE
