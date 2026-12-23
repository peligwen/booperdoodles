-- PallyProof: spell data and spell lookups.
-- Blessing and aura numbers are PallyPower's, so assignments mean the same thing in both addons.

local _, ns = ...
local PP = ns.PP
local safe, issecret = PP.safe, PP.issecret

-- ranks / greaterRanks: { minimum target level, spell ID }, highest rank first (PallyPower's Classic tables).
PP.BLESSINGS = {
	[1] = { key = "WISDOM", label = "Wisdom", id = 19742, greater = 25894,
		icon = "Interface\\Icons\\Spell_Holy_SealOfWisdom",
		ranks = { {55, 27142}, {50, 25290}, {44, 19854}, {34, 19853}, {24, 19852}, {14, 19850}, {4, 19742} },
		greaterRanks = { {55, 27143}, {50, 25918}, {44, 25894} } },
	[2] = { key = "MIGHT", label = "Might", id = 19740, greater = 25782,
		icon = "Interface\\Icons\\Spell_Holy_FistOfJustice",
		ranks = { {60, 27140}, {50, 25291}, {42, 19838}, {32, 19837}, {22, 19836}, {12, 19835}, {4, 19834}, {0, 19740} },
		greaterRanks = { {60, 27141}, {50, 25916}, {42, 25782} } },
	[3] = { key = "KINGS", label = "Kings", id = 20217, greater = 25898,
		icon = "Interface\\Icons\\Spell_Magic_MageArmor",
		ranks = { {10, 20217} },
		greaterRanks = { {50, 25898} } },
	[5] = { key = "LIGHT", label = "Light", id = 19977, greater = 25890,
		icon = "Interface\\Icons\\Spell_Holy_PrayerOfHealing02",
		ranks = { {59, 27144}, {50, 19979}, {40, 19978}, {30, 19977} },
		greaterRanks = { {59, 27145}, {50, 25890} } },
	[6] = { key = "SANCTUARY", label = "Sanctuary", id = 20911, greater = 25899,
		icon = "Interface\\Icons\\Spell_Nature_LightningShield",
		ranks = { {60, 27168}, {50, 20914}, {40, 20913}, {30, 20912}, {20, 20911} },
		greaterRanks = { {60, 27169}, {50, 25899} } },
}

-- Greater Blessings cost a Symbol of Kings unless you have the Reagent Economy legacy talent
-- ("Your class abilities no longer require reagents purchasable from vendors").
PP.SYMBOL_OF_KINGS = 21177
PP.REAGENT_ECONOMY_ID = 1225503
PP.GREATER_MIN_LEVEL = 50 -- used when a Greater Blessing is known only by name
-- Order used when cycling a blessing in the assignment window (0 = nothing).
PP.BLESSING_CYCLE = { 0, 3, 1, 2, 5, 6 }

-- Your rule: Kings > Wisdom > Might for anyone with mana, Kings > Might for warriors and rogues.
-- Light and Sanctuary only go to classes once those are covered and spare paladins remain.
-- Melee specs of mana classes (Enhancement, Feral, Retribution) go Kings > Might > Wisdom.
PP.MANA_CLASSES = { [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true }
PP.PRIORITY_MANA = { 3, 1, 2, 5, 6 }
PP.PRIORITY_NOMANA = { 3, 2, 5, 6 }
PP.PRIORITY_MELEE = { 3, 2, 1, 5, 6 }

PP.AURAS = {
	[1] = { label = "Devotion", id = 465, icon = "Interface\\Icons\\Spell_Holy_DevotionAura" },
	[2] = { label = "Retribution", id = 7294, icon = "Interface\\Icons\\Spell_Holy_AuraOfLight" },
	[3] = { label = "Concentration", id = 19746, icon = "Interface\\Icons\\Spell_Holy_MindSooth" },
	[4] = { label = "Shadow Res", id = 19876, icon = "Interface\\Icons\\Spell_Shadow_SealOfKings" },
	[5] = { label = "Frost Res", id = 19888, icon = "Interface\\Icons\\Spell_Frost_WizardMark" },
	[6] = { label = "Fire Res", id = 19891, icon = "Interface\\Icons\\Spell_Fire_SealOfFire" },
	[7] = { label = "Sanctity", id = 20218, icon = "Interface\\Icons\\Spell_Holy_MindVision" },
}
PP.MAX_AURAS = 7
PP.AURA_AUTO_ORDER = { 1, 3, 2, 7, 6, 5, 4 }

PP.SEALS = {
	RIGHTEOUSNESS = { label = "Righteousness", id = 21084, icon = "Interface\\Icons\\Ability_ThunderBolt" },
	COMMAND = { label = "Command", id = 20375, icon = "Interface\\Icons\\Ability_Warrior_InnerRage" },
	FURY = { label = "Fury", id = 1311656, icon = "Interface\\Icons\\Spell_Holy_SealOfFury" },
	WISDOM = { label = "Wisdom", id = 20166, icon = "Interface\\Icons\\Spell_Holy_RighteousnessAura" },
	LIGHT = { label = "Light", id = 20165, icon = "Interface\\Icons\\Spell_Holy_HealingAura" },
	CRUSADER = { label = "Crusader", id = 21082, icon = "Interface\\Icons\\Spell_Holy_HolySmite" },
	JUSTICE = { label = "Justice", id = 20164, icon = "Interface\\Icons\\Spell_Holy_SealOfWrath" },
}
PP.SEAL_CYCLE = { "NONE", "RIGHTEOUSNESS", "COMMAND", "FURY", "WISDOM", "LIGHT", "CRUSADER", "JUSTICE" }

-- Judgement jobs. On Forever, Judgement keeps your seal and the debuffs last 40 s (Justice: 10 s).
PP.JUDGEMENTS = {
	[1] = { label = "Wisdom", seal = "WISDOM", debuff = 20186, duration = 40, icon = "Interface\\Icons\\Spell_Holy_RighteousnessAura" },
	[2] = { label = "Light", seal = "LIGHT", debuff = 20185, duration = 40, icon = "Interface\\Icons\\Spell_Holy_HealingAura" },
	[3] = { label = "Crusader", seal = "CRUSADER", debuff = 21183, duration = 40, icon = "Interface\\Icons\\Spell_Holy_HolySmite" },
	[4] = { label = "Justice", seal = "JUSTICE", debuff = 20184, duration = 10, icon = "Interface\\Icons\\Spell_Holy_SealOfWrath" },
}
PP.MAX_JUDGE = 4
PP.JUDGE_AUTO_ORDER = { 1, 2, 3 }

-- Unsealed Wrath (Retribution 31-point talent): each melee hit stores an Echo of your seal,
-- up to 3, for 15 s. A hit with a different seal releases them all. One Echo buff per seal.
PP.UNSEALED_WRATH_ID = 1310735
PP.UNSEALED_WRATH_ICON = "Interface\\Icons\\Spell_Holy_BlessedResillience"
PP.ECHO_MAX = 3
PP.ECHO_DURATION = 15
PP.ECHOES = {
	FURY = 1311701, COMMAND = 1311703, RIGHTEOUSNESS = 1311704,
	JUSTICE = 1311705, LIGHT = 1328198, WISDOM = 1328206,
}

PP.RF_ID = 25780
PP.RF_ICON = "Interface\\Icons\\Spell_Holy_SealOfFury"
PP.JUDGEMENT_ID = 20271
PP.JUDGEMENT_ICON = "Interface\\Icons\\Spell_Holy_RighteousFury"
PP.READY_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
PP.WAIT_ICON = "Interface\\RaidFrame\\ReadyCheck-Waiting"
PP.COMBAT_ICON = "Interface\\Icons\\Ability_DualWield" -- crossed swords

---------------------------------------------------------------------------
-- Spell API (modern C_ calls first, legacy globals as a fallback)
---------------------------------------------------------------------------
local function valid(spell)
	local t = type(spell)
	return (t == "number" and spell > 0) or (t == "string" and spell ~= "")
end

-- name, icon, spellID
function PP:SpellInfo(spell)
	if not valid(spell) then return end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, spell)
		if ok and type(info) == "table" and not issecret(info.name) then
			return info.name, info.iconID, info.spellID
		end
		return
	end
	local name, _, icon, _, _, _, id = safe(_G.GetSpellInfo, spell)
	return name, icon, id
end

function PP:SpellSubtext(spell)
	if not valid(spell) then return end
	if C_Spell and C_Spell.GetSpellSubtext then return safe(C_Spell.GetSpellSubtext, spell) end
	return safe(_G.GetSpellSubtext, spell)
end

function PP:IsKnown(id)
	if not valid(id) then return false end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		return PP.flag(C_SpellBook.IsSpellKnown, false, id)
	end
	if _G.IsPlayerSpell and PP.flag(_G.IsPlayerSpell, false, id) then return true end
	return PP.flag(_G.IsSpellKnown, false, id)
end

-- true / false / nil (nil = the client cannot tell, e.g. for yourself)
function PP:InRange(spell, unit)
	if not valid(spell) then return nil end
	local r
	if C_Spell and C_Spell.IsSpellInRange then
		r = safe(C_Spell.IsSpellInRange, spell, unit)
	else
		r = safe(_G.IsSpellInRange, spell, unit)
		if r == 1 then r = true elseif r == 0 then r = false end
	end
	if r == true or r == false then return r end
	return nil
end

-- Spell names come from the client so they match your game language.
-- They can be missing right after login, so they are looked up on demand.
local nameCache = {}
function PP:ResetSpellCache() wipe(nameCache) end

function PP:NameOf(id)
	if not id then return nil end
	local cached = nameCache[id]
	if cached then return cached end
	local name = self:SpellInfo(id)
	if name then nameCache[id] = name end
	return name
end

function PP:IconOf(id, fallback)
	local _, icon = self:SpellInfo(id)
	return icon or fallback
end

-- Known by name: the client resolves a name to the spell in your spellbook.
function PP:KnowsName(name)
	if not name then return false end
	local _, _, id = self:SpellInfo(name)
	return id ~= nil and self:IsKnown(id)
end

---------------------------------------------------------------------------
-- What this character can cast
---------------------------------------------------------------------------
function PP:BlessName(b) local d = self.BLESSINGS[b]; return d and self:NameOf(d.id) end
function PP:GreaterName(b) local d = self.BLESSINGS[b]; return d and self:NameOf(d.greater) end
function PP:AuraName(a) local d = self.AURAS[a]; return d and self:NameOf(d.id) end
function PP:SealName(key) local d = self.SEALS[key]; return d and self:NameOf(d.id) end
-- Display name: the real spell name ("Seal of the Crusader") when the client has it.
function PP:SealText(key) local d = self.SEALS[key]; return d and (self:SealName(key) or ("Seal of " .. d.label)) end
function PP:RFName() return self:NameOf(self.RF_ID) end
function PP:JudgeDebuffName(role) local d = self.JUDGEMENTS[role]; return d and self:NameOf(d.debuff) end

function PP:KnowsBlessing(b)
	local d = self.BLESSINGS[b]
	if not d then return false end
	for _, r in ipairs(d.ranks) do
		if self:IsKnown(r[2]) then return true end
	end
	return false
end

-- Highest rank number known, for PallyPower's SELF message (0 = not known).
function PP:BlessingRank(b)
	local d = self.BLESSINGS[b]
	if not d then return 0 end
	for _, r in ipairs(d.ranks) do
		if self:IsKnown(r[2]) then
			local sub = self:SpellSubtext(r[2])
			local n = sub and tonumber(sub:match("(%d+)"))
			return math.min(n or 1, 15)
		end
	end
	return 0
end

function PP:KnowsAura(a) return self:KnowsName(self:AuraName(a)) end

function PP:AuraRank(a)
	local name = self:AuraName(a)
	if not self:KnowsName(name) then return 0 end
	local _, _, id = self:SpellInfo(name)
	local sub = self:SpellSubtext(id)
	local n = sub and tonumber(sub:match("(%d+)"))
	return math.min(n or 1, 15)
end

function PP:KnowsSeal(key) return key ~= "NONE" and self:KnowsName(self:SealName(key)) end

-- The rank to cast on a target: the best known rank the target is high enough for.
-- Returns the cast name ("Blessing of Might" or "Blessing of Might(Rank 4)") and that rank's spell ID.
function PP:BlessingCastFor(b, unit)
	local d = self.BLESSINGS[b]
	local base = self:BlessName(b)
	if not d or not base then return nil end
	local level = safe(UnitLevel, unit)
	if not level or level <= 0 then level = 60 end
	local highestKnown
	for _, r in ipairs(d.ranks) do
		if self:IsKnown(r[2]) then
			highestKnown = highestKnown or r[2]
			if level >= r[1] then
				if r[2] == highestKnown then return base, r[2] end
				local sub = self:SpellSubtext(r[2])
				if sub and sub ~= "" then return base .. "(" .. sub .. ")", r[2] end
				return base, r[2]
			end
		end
	end
	return nil -- target too low for every rank you know
end

---------------------------------------------------------------------------
-- Greater Blessings
---------------------------------------------------------------------------
-- The greater rank to cast: name, spell ID (nil if only known by name), and the lowest
-- level a class member needs to receive it. Lower members get the normal blessing instead.
function PP:GreaterCastFor(b)
	local d = self.BLESSINGS[b]
	local base = self:GreaterName(b)
	if not d or not base then return nil end
	for _, r in ipairs(d.greaterRanks or {}) do
		if self:IsKnown(r[2]) then return base, r[2], r[1] end
	end
	-- Forever may file it under a new spell ID; the spellbook still resolves it by name.
	if self:KnowsName(base) then return base, nil, self.GREATER_MIN_LEVEL end
	return nil
end

function PP:KnowsGreater(b) return self:GreaterCastFor(b) ~= nil end

function PP:KnowsAnyGreater()
	for b in pairs(self.BLESSINGS) do
		if self:KnowsGreater(b) then return true end
	end
	return false
end

function PP:HasReagentEconomy()
	local id = self.REAGENT_ECONOMY_ID
	if self:IsKnown(id) or PP.flag(_G.IsPlayerSpell, false, id) then return true end
	if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
		local aura = safe(C_UnitAuras.GetPlayerAuraBySpellID, id)
		if type(aura) == "table" then return true end
	end
	local name = self:NameOf(id)
	return name ~= nil and self:KnowsName(name)
end

function PP:SymbolCount()
	local fn = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
	local n = safe(fn, self.SYMBOL_OF_KINGS)
	return type(n) == "number" and n or 0
end

-- Whether your class blessings go out as Greater Blessings right now, and why.
-- Setting (per character): "auto" = on in a party/raid when Reagent Economy makes them free,
-- "on" = always in a party/raid (uses Symbols of Kings without the talent), "off" = never.
function PP:GreaterSetting() return (self.char and self.char.greater) or "auto" end

function PP:GreaterAutoDefault() return self:HasReagentEconomy() end

function PP:UseGreater()
	local mode = self:GreaterSetting()
	if mode == "off" then return false, "off" end
	local free = self:HasReagentEconomy()
	if mode == "auto" and not free then return false, "auto" end
	if not self:KnowsAnyGreater() then return false, "unknown" end
	if not IsInGroup() then return false, "solo" end
	if not free and self:SymbolCount() == 0 then return false, "nosymbols" end
	return true, free and "free" or "symbols"
end

local GREATER_WHY = {
	off = "off",
	auto = "auto: off (no Reagent Economy talent)",
	unknown = "on, but you don't know any yet",
	solo = "on in a party or raid",
	nosymbols = "on, but you're out of Symbols of Kings",
	free = "ON (free: Reagent Economy)",
	symbols = "ON (uses Symbols of Kings)",
}
function PP:GreaterText()
	local on, why = self:UseGreater()
	local text = GREATER_WHY[why] or tostring(why)
	if why == "free" and self:GreaterSetting() == "auto" then text = "ON (auto: Reagent Economy)" end
	if why == "symbols" then text = text .. ", " .. self:SymbolCount() .. " left" end
	return text, on
end

-- Flip greater on/off. Landing on what "auto" would pick goes back to auto.
function PP:ToggleGreater()
	local mode = self:GreaterSetting()
	local on = (mode == "on") or (mode == "auto" and self:GreaterAutoDefault())
	local want = not on
	if want == self:GreaterAutoDefault() then
		self.char.greater = "auto"
	else
		self.char.greater = want and "on" or "off"
	end
	self:Print("Greater Blessings: " .. (self:GreaterText()))
	self:MarkDirty()
end
