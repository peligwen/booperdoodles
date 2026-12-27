-- Bar None: what kind of spell something is, who it goes to, and the macro that does it.

local _, ns = ...
local B = ns.B
local safe = B.safe

---------------------------------------------------------------------------
-- Kinds of spell. side = who it can be cast on.
-- An order is a list of places to try: "mouseover target self".
---------------------------------------------------------------------------
B.KINDS = {
	{ key = "heal",   label = "Heals",          side = "friend", default = "mouseover target self" },
	{ key = "dispel", label = "Cures, dispels", side = "friend", default = "mouseover target self" },
	{ key = "buff",   label = "Buffs",          side = "friend", default = "mouseover target self" },
	{ key = "res",    label = "Resurrections",  side = "corpse", default = "mouseover target" },
	{ key = "taunt",  label = "Taunts",         side = "enemy",  default = "mouseover target" },
	{ key = "attack", label = "Attacks",        side = "enemy",  default = "target" },
	{ key = "both",   label = "Heal or harm",   side = "both",   default = "mouseover target" },
	{ key = "ground", label = "Ground spells",  side = "ground", default = "cursor" },
	{ key = "other",  label = "Everything else", side = "none",  default = "" },
}
local KIND = {}
for _, k in ipairs(B.KINDS) do KIND[k.key] = k end
B.KIND = KIND

-- The orders the window steps through, for each side.
B.PRESETS = {
	friend = { "mouseover target self", "mouseover target", "mouseover self", "target self", "target", "self" },
	corpse = { "mouseover target", "target" },
	enemy = { "target", "mouseover target", "focus target" },
	both = { "mouseover target", "mouseover target self", "target" },
	ground = { "cursor", "aim", "self" },
	none = { "" },
}

local ALLOWED = {
	friend = { mouseover = true, target = true, focus = true, self = true },
	corpse = { mouseover = true, target = true, focus = true },
	enemy = { mouseover = true, target = true, focus = true },
	both = { mouseover = true, target = true, focus = true, self = true },
	ground = { cursor = true, aim = true, self = true },
	none = {},
}

local WORDS = { mouseover = "mouseover", target = "target", focus = "focus", self = "yourself",
	cursor = "at your cursor", aim = "you aim it" }
function B.OrderText(order)
	local out = {}
	for word in order:gmatch("%S+") do out[#out + 1] = WORDS[word] or word end
	return #out > 0 and table.concat(out, " > ") or "no target needed"
end

-- A typed order, tidied, or nil and the word that doesn't fit this kind.
function B.ParseOrder(kind, text)
	local allowed, out, used = ALLOWED[KIND[kind].side], {}, {}
	for word in text:lower():gmatch("%a+") do
		if word == "me" or word == "player" or word == "yourself" then word = "self" end
		if not allowed[word] then return nil, word end
		if not used[word] then out[#out + 1] = word end
		used[word] = true
	end
	if #out == 0 then return nil, "" end
	return table.concat(out, " ")
end

---------------------------------------------------------------------------
-- Which kind a spell is. The game only says helpful or harmful, so the rest go by name. Any
-- rank's ID gives the name in your game's language. Something helpful that isn't listed
-- counts as a buff, which goes to the same people as a heal unless you change one.
---------------------------------------------------------------------------
local LISTS = {
	heal = { 2050, 2054, 2060, 2061, 139, 596, 17, 34861, 33076, 32546, -- priest
		5185, 8936, 774, 18562, 33763, 48438,                             -- druid
		635, 19750, 633,                                                  -- paladin
		331, 8004, 1064, 61295, 974 },                                    -- shaman
	dispel = { 1152, 4987, 8946, 2893, 2782, 475, 528, 552, 526, 2870 },
	both = { 527, 20473, 47540 },        -- Dispel Magic, Holy Shock, Penance
	res = { 2006, 7328, 2008, 20484, 50769 },
	taunt = { 355, 6795, 62124, 694, 20736 },
	ground = { 10, 2120, 5740, 1510, 16914, 1725, 1543, 32375 },
}

function B.SpellInfo(spell)
	local get = C_Spell and C_Spell.GetSpellInfo
	local info = safe(get, spell)
	if type(info) ~= "table" or type(info.name) ~= "string" or B.issecret(info.name) then return nil end
	return info.name, info.spellID, info.iconID
end

local byName
function B:KindOf(id, name)
	if not byName then
		byName = {}
		for kind, ids in pairs(LISTS) do
			for _, spell in ipairs(ids) do
				local n = B.SpellInfo(spell)
				if n then byName[n] = kind end
			end
		end
	end
	if byName[name] then return byName[name] end
	local helpful = safe(C_Spell.IsSpellHelpful, id) == true
	local harmful = safe(C_Spell.IsSpellHarmful, id) == true
	if helpful and harmful then return "both" end
	return helpful and "buff" or harmful and "attack" or "other"
end
B:On("SPELLS_CHANGED", function() byName = nil end)

-- Everything a hotkey needs to know about a spell (an ID or a name), or nil and why not.
function B:Describe(spell)
	local name, id = B.SpellInfo(spell)
	if not name then return nil, "You don't know that spell." end
	-- Looked up by name, the game only finds spells in your spellbook
	local _, best = B.SpellInfo(name)
	if not best then return nil, "You don't know " .. name .. "." end
	if safe(C_Spell.IsSpellPassive, id) == true then return nil, name .. " is passive, so it can't have a key." end
	local rank
	if best ~= id then -- a lower rank: the key keeps casting that one
		local text = safe(C_Spell.GetSpellSubtext, id)
		if type(text) == "string" and text:find("%d") then rank = text end
	end
	return { spell = name, id = id, kind = self:KindOf(id, name), rank = rank }
end

---------------------------------------------------------------------------
-- The macro
---------------------------------------------------------------------------
function B:KindOrder(kind)
	return self.db.orders[kind] or KIND[kind].default
end

function B:OrderOf(bind)
	return bind.order or self:KindOrder(bind.kind)
end

local function clauses(unit, side)
	local at = unit and ("@" .. unit .. ",") or ""
	if side == "friend" then return "[" .. at .. "help,nodead]" end
	if side == "corpse" then return "[" .. at .. "help,dead]" end
	if side == "enemy" then return "[" .. at .. "harm,nodead]" end
	return "[" .. at .. "help,nodead][" .. at .. "harm,nodead]"
end

function B:Macro(bind)
	local name = bind.spell .. (bind.rank and ("(" .. bind.rank .. ")") or "")
	local side = KIND[bind.kind].side
	if side == "none" then return "/cast " .. name end
	local words, out = {}, {}
	for word in self:OrderOf(bind):gmatch("%S+") do words[#words + 1] = word end
	for i, word in ipairs(words) do
		if word == "target" then
			-- Last in line, cast it the ordinary way, so the game says what's wrong if it can't
			out[i] = i == #words and "[]" or clauses(nil, side)
		elseif word == "self" then out[i] = "[@player]"
		elseif word == "cursor" then out[i] = "[@cursor]"
		elseif word == "aim" then out[i] = "[@none]"
		else out[i] = clauses(word, side) end
	end
	return "/cast " .. table.concat(out) .. " " .. name
end
