-- Consumeration: the slots, what's on you, and what's missing.
--
-- The slots: Food, Flask, Elixir 1-2 (1 to 5 of them), Alcohol, Weapon, Off hand while you hold a
-- weapon there, and Potion 1-5 (1 to 5 potion slots). Each holds the one item you picked for it
-- (right-click an icon, or the slots window): nothing you use ever fills or changes a slot, and your
-- key only ever uses the items you picked. The bar shows Food and applicable assigned slots.
-- Your key puts back whatever's missing except potions, which you drink by clicking them.
--
-- A slot is up while its item's buff is on you: the buff its use casts (by spell, or by that spell's
-- name), or one named like the item; for Food also Well Fed (or an "Increased ..." food buff). When
-- an item's buff goes by some other name, you pick it for the slot (right-click > Buff it gives).
--
-- Forever hides your buffs from addons in combat, so in combat everything runs on the last
-- reading taken before the pull.

local _, ns = ...
local C = ns.C
local safe, issecret, flag = C.safe, C.issecret, C.flag

local HUGE = C.HUGE
local SLOT_MH, SLOT_OH = 16, 17
local CLASS_CONSUMABLE, CLASS_TRADE, CLASS_WEAPON, SUBCLASS_POLE = 0, 7, 2, 20
local SUB_POTION, SUB_ELIXIR, SUB_FLASK, SUB_FOOD, SUB_ENHANCE, SUB_BANDAGE = 1, 2, 3, 5, 6, 7
local MAX_ELIXIRS, MAX_POTIONS = 5, 5

C.MAX_ELIXIRS, C.MAX_POTIONS = MAX_ELIXIRS, MAX_POTIONS
local GROUP_MAX = { elixir = MAX_ELIXIRS, potion = MAX_POTIONS }

-- The n-th slot of a numbered group: elixir1-5; potion, potion2-5 (the first potion slot keeps the
-- key it has always had, so saved slots and /cons clear potion carry on).
function C.GroupKey(group, i)
	if group == "potion" and i == 1 then return "potion" end
	return group .. i
end

C.SLOTS = {
	{ key = "food", cat = "food", label = "Food", icon = "Interface\\Icons\\INV_Misc_Fork&Knife" },
	{ key = "flask", cat = "flask", label = "Flask", icon = "Interface\\Icons\\INV_Potion_62" },
}
for i = 1, MAX_ELIXIRS do
	table.insert(C.SLOTS, { key = "elixir" .. i, cat = "elixir", group = "elixir", n = i, label = "Elixir " .. i, icon = "Interface\\Icons\\INV_Potion_32" })
end
table.insert(C.SLOTS, { key = "alcohol", cat = "alcohol", label = "Alcohol", icon = "Interface\\Icons\\INV_Drink_04" })
table.insert(C.SLOTS, { key = "weapon", cat = "weapon", label = "Weapon", inv = SLOT_MH, icon = "Interface\\Icons\\INV_Stone_02" })
table.insert(C.SLOTS, { key = "offhand", cat = "weapon", label = "Off hand", inv = SLOT_OH, icon = "Interface\\Icons\\INV_Stone_02" })
-- Last in line, and always on the bar once filled. Only a click on a potion's own icon drinks it (in
-- combat too): your key never does, so pressing it again and again can't waste one.
for i = 1, MAX_POTIONS do
	table.insert(C.SLOTS, { key = C.GroupKey("potion", i), cat = "potion", group = "potion", n = i, label = "Potion " .. i, icon = "Interface\\Icons\\INV_Potion_41" })
end
C.SLOT_BY_KEY = {}
for _, d in ipairs(C.SLOTS) do C.SLOT_BY_KEY[d.key] = d end
C.CAT_TEXT = { food = "food", flask = "flask", elixir = "elixir", alcohol = "alcohol", weapon = "weapon oil, stone, poison or fishing lure", potion = "potion" }
C.WHERE = { weapon = " (main hand)", offhand = " (off hand)" }

local auras = {}     -- [name] = { spellId, exp (nil unknown, 0 never ends), dur, mine, inst, remaining, changedAt }
local spellsUp = {}  -- [spellId] = expiry or 0 in the last reading
local auraRead = false
local weapons = { [SLOT_MH] = {}, [SLOT_OH] = {} } -- { item, exp, read, changedAt, swappedAt }

C.pending = {}    -- [key] = until when a slot counts as "on its way" after a press
C.prevStatus = {} -- [key] = status at the last good reading (to notice things wearing off)
C.states = {}

local WELL_FED
local function WellFedName()
	if not WELL_FED then
		for _, id in ipairs({ 19705, 24799 }) do
			WELL_FED = C.SpellName(id)
			if WELL_FED then break end
		end
		WELL_FED = WELL_FED or "Well Fed"
	end
	return WELL_FED
end

local function IsPole(id)
	local classID, subID = C.ItemClass(id)
	return classID == CLASS_WEAPON and subID == SUBCLASS_POLE
end

local function IsWeapon(id)
	return id ~= nil and (C.ItemClass(id)) == CLASS_WEAPON
end
C.IsWeapon = IsWeapon

---------------------------------------------------------------------------
-- Reading your buffs
---------------------------------------------------------------------------

-- True while the client withholds buff data from addons (combat, boss fights).
-- It may then hand back nothing at all, so a reading taken then proves nothing.
function C:AurasRestricted()
	if InCombatLockdown() then return true end
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		return safe(C_Secrets.ShouldAurasBeSecret) == true
	end
	return false
end

-- false = hidden, nil = end of the list, true + fields = one buff.
local function ReadAura(i)
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok or issecret(data) then return false end
		if not data then return nil end
		return true, data.name, data.spellId, data.expirationTime, data.duration, data.sourceUnit, data.auraInstanceID
	elseif _G.UnitAura then
		local ok, name, _, _, _, dur, exp, src, _, _, spellId = pcall(_G.UnitAura, "player", i, "HELPFUL")
		if not ok then return false end
		if name == nil then return nil end
		return true, name, spellId, exp, dur, src, nil
	end
	return false
end

-- Takes a fresh reading of your buffs. Returns false (keeping the last reading) when it can't.
function C:ScanAuras()
	if self:AurasRestricted() then return false end
	local now = GetTime()
	local seen, ids = {}, {}
	for i = 1, 60 do
		local ok, name, spellId, exp, dur, src, inst = ReadAura(i)
		if ok == nil then break end
		if ok == false or issecret(name) or issecret(spellId) then return false end
		if type(name) == "string" then
			if issecret(exp) or type(exp) ~= "number" then exp = nil end
			if issecret(dur) or type(dur) ~= "number" then dur = nil end
			if issecret(inst) then inst = nil end
			local mine
			if not issecret(src) and src ~= nil then mine = flag(UnitIsUnit, src == "player", src, "player") end
			local old = auras[name]
			if old and old.spellId == spellId and not (inst and old.inst and inst ~= old.inst) then
				dur = dur or old.dur
				inst = inst or old.inst
				if not exp or (exp == 0 and old.exp and old.exp > 0) then exp = old.exp end
			end
			if exp == 0 and dur and dur > 0 then exp = nil end
			-- An unreadable timer cannot displace a known expiry.
			local remaining = exp and (exp == 0 and HUGE or exp - now) or -HUGE
			local prev = seen[name]
			if not prev or remaining > prev.remaining then
				seen[name] = { spellId = spellId, exp = exp, dur = dur, mine = mine, inst = inst, remaining = remaining }
			end
			if spellId then ids[spellId] = exp or 0 end
		end
	end
	for name, a in pairs(seen) do
		local prev = auras[name]
		if not prev then
			a.changedAt = auraRead and now or 0
		elseif (a.inst and prev.inst and a.inst ~= prev.inst) or (a.exp and prev.exp and a.exp > prev.exp + 0.5) then
			a.changedAt = now -- put on again
		else
			a.changedAt = prev.changedAt
		end
	end
	auras, spellsUp = seen, ids
	self.auraReadAt = now
	auraRead = true
	return true
end

---------------------------------------------------------------------------
-- Weapon enchants
---------------------------------------------------------------------------

-- Seconds left on a weapon's temporary enchant (nil = none), and whether that could be read.
local function TempEnchantLeft(inv)
	if C_PaperDollInfo and C_PaperDollInfo.GetTemporaryEnchantmentInfo then
		local ok, info = pcall(C_PaperDollInfo.GetTemporaryEnchantmentInfo, inv)
		if ok then
			if issecret(info) then return nil, false end
			if info == nil then return nil, true end
			local ms = info.remainingTimeMs
			if issecret(ms) then return nil, false end
			if type(ms) ~= "number" then return nil, false end
			return ms / 1000, true
		end
	end
	if _G.GetWeaponEnchantInfo then
		local ok, hasMH, mhMs, _, _, hasOH, ohMs = pcall(_G.GetWeaponEnchantInfo)
		if ok and not issecret(hasMH) and not issecret(hasOH) and not issecret(mhMs) and not issecret(ohMs) then
			if inv == SLOT_MH then
				if not hasMH then return nil, true end
				if type(mhMs) == "number" then return mhMs / 1000, true end
				return nil, false
			end
			if not hasOH then return nil, true end
			if type(ohMs) == "number" then return ohMs / 1000, true end
			return nil, false
		end
	end
	return nil, false
end

function C:ScanWeapons()
	local now = GetTime()
	local restricted = self:AurasRestricted()
	for _, inv in ipairs({ SLOT_MH, SLOT_OH }) do
		local w = weapons[inv]
		local ok, item = pcall(GetInventoryItemID, "player", inv)
		if ok and not issecret(item) and item ~= w.item then
			w.item = item
			w.exp, w.read = nil, nil
			w.swappedAt = now
		end
		if not restricted then
			local left, known = TempEnchantLeft(inv)
			if known then
				local exp = left and ((left >= HUGE) and HUGE or (now + left)) or nil
				if exp and w.read and (not w.exp or exp > w.exp + 5) then w.changedAt = now end
				w.exp = exp
				w.read = true
			end
		end
	end
end

function C:HasOffhandWeapon()
	return IsWeapon(weapons[SLOT_OH].item)
end

---------------------------------------------------------------------------
-- Your bags
---------------------------------------------------------------------------

-- fn(id, bag, slot) for each item in your bags; stops (and returns bag, slot) when fn returns true.
function C.EachBagItem(fn)
	for bag = 0, C.LAST_BAG do
		for slot = 1, (safe(C.NumSlots, bag) or 0) do
			local id = safe(C.SlotItemID, bag, slot)
			if id and fn(id, bag, slot) then return bag, slot end
		end
	end
end
local EachBagItem = C.EachBagItem

function C:FindInBags(id)
	if not id then return nil end
	return EachBagItem(function(x) return x == id end)
end

---------------------------------------------------------------------------
-- What kind of consumable is it?
---------------------------------------------------------------------------
local ALCOHOL_WORDS = { "Rum", "Grog", "Stout", "Ale", "Brew", "Wine", "Mead", "Beer", "Lager", "Whiskey", "Whisky",
	"Cider", "Vodka", "Bourbon", "Port", "Sake", "Brandy", "Moonshine", "Champagne", "Liquor", "Scotch" }

local function IsAlcoholName(name)
	if type(name) ~= "string" then return false end
	for _, w in ipairs(ALCOHOL_WORDS) do
		if name:find("%f[%a]" .. w .. "%f[%A]") then return true end
	end
	return false
end

local function IsFlaskName(name)
	return type(name) == "string" and name:find("%f[%a]Flask%f[%A]") ~= nil
end

local function IsWeaponEnhanceName(name)
	if type(name) ~= "string" then return false end
	return name:find(" Oil$") ~= nil or name:find("Sharpening Stone") ~= nil or name:find("Weightstone") ~= nil
		or name:find(" Poison$") ~= nil or name:find(" Poison [IVX]+$") ~= nil
end

local function IsPotionName(name)
	return type(name) == "string" and name:find("%f[%a]Potion%f[%A]") ~= nil
end

-- Elixirs and jujus go in elixir slots whatever their tooltip says.
local function IsElixirName(name)
	return type(name) == "string" and (name:find("%f[%a]Elixir%f[%A]") ~= nil or name:find("^Juju ") ~= nil)
end

-- Longest time a piece of text mentions, in minutes ("1 hr", "2 hours", "30 min", "1800 sec").
-- Cooldowns don't count. nil when it mentions none.
local UNIT_MINUTES = {
	hour = 60, hours = 60, hr = 60, hrs = 60,
	min = 1, mins = 1, minute = 1, minutes = 1,
	sec = 1 / 60, secs = 1 / 60, second = 1 / 60, seconds = 1 / 60,
}
local function TextMinutes(t)
	t = t:gsub("%b()", function(p) return p:lower():find("cooldown") and "" or p end)
	t = t:gsub("[Cc]ooldown remaining:.*", ""):gsub("(%d),(%d%d%d)", "%1%2")
	local best
	for n, unit in t:gmatch("(%d+%.?%d*)%s*(%a+)") do
		local per = UNIT_MINUTES[unit:lower()]
		if per and tonumber(n) then best = math.max(best or 0, tonumber(n) * per) end
	end
	return best
end

-- An item's "Use:" text, or nil when it hasn't loaded yet (asks the game for it, so it's there next time).
local useTextCache = {}
local function UseText(id)
	if useTextCache[id] then return useTextCache[id] end
	local texts = {}
	local spellID = C.ItemSpell(id)
	if spellID and C_Spell and C_Spell.GetSpellDescription then
		local d = safe(C_Spell.GetSpellDescription, spellID)
		if type(d) == "string" and d:find("%a") then texts[#texts + 1] = d end
	end
	if C_TooltipInfo and C_TooltipInfo.GetItemByID then
		local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
		if ok and type(data) == "table" and type(data.lines) == "table" then
			local use = _G.ITEM_SPELL_TRIGGER_ONUSE or "Use:"
			for _, line in ipairs(data.lines) do
				local t = line.leftText
				if type(t) == "string" and not issecret(t) then
					local rest = (t:sub(1, #use) == use and t:sub(#use + 1)) or (t:sub(1, 4) == "Use:" and t:sub(5))
					if rest and rest:find("%a") then texts[#texts + 1] = rest end
				end
			end
		end
	end
	if #texts == 0 then
		if spellID and C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, spellID) end
		if not C.ItemCached(id) and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil
	end
	useTextCache[id] = table.concat(texts, "\n")
	return useTextCache[id]
end

-- Minutes of buff an item gives: a number, 0 when its text mentions no time, nil when unreadable.
local function BuffMinutes(id)
	local t = UseText(id)
	if not t then return nil end
	return TextMinutes(t) or 0
end

local function IsFoodText(t)
	if not t then return false end
	t = t:lower()
	return t:find("well fed") ~= nil or t:find("while eating") ~= nil or t:find("seconds eating", 1, true) ~= nil
		or t:find("remain seated", 1, true) ~= nil or t:find("while drinking", 1, true) ~= nil
end

-- A food that only gives health or mana while you eat (Roasted Quail, most fish, conjured bread):
-- no buff, so never your Food, picked or learned. Told by what it says it does: no "well fed", no
-- "increases" or "gain", and no time of a minute or more. nil while that can't be read yet.
function C:IsPlainFood(id)
	local t = id and UseText(id)
	if not t then return nil end
	local l = t:lower()
	if l:find("well fed", 1, true) or l:find("increas", 1, true) or l:find("gain", 1, true) then return false end
	local mins = TextMinutes(t)
	return not (mins and mins >= 1)
end

-- Feasts and banquets: food for the Food slot whatever their type says.
local function IsFeastName(name)
	return type(name) == "string" and (name:find("%f[%a]Feast%f[%A]") ~= nil or name:find("%f[%a]Banquet%f[%A]") ~= nil)
end

-- Things with a long buff that aren't consumables for a slot.
local NOT_CONSUMES = { "Chronoboon" }
local function IsNotConsume(name)
	if type(name) ~= "string" then return false end
	for _, w in ipairs(NOT_CONSUMES) do
		if name:find(w, 1, true) then return true end
	end
	return false
end

C.BuffMinutes = BuffMinutes
C.TextMinutes = TextMinutes

-- Fishing lures go on your fishing pole: weapon enhancements, for the Weapon slot while you hold
-- the pole. Known by id, by name, or by "fishing pole" in what they do.
local LURE_IDS = { [6529] = true, [6530] = true, [6532] = true, [6533] = true, [6811] = true, [7307] = true }
local LURE_WORDS = { "Bauble", "Nightcrawlers", "Fish Attractor", "Fish Lens", "Flesh Eating Worm", "Fish Hook", "Glow Worm" }
local function IsLureName(name)
	if type(name) ~= "string" then return false end
	for _, w in ipairs(LURE_WORDS) do
		if name:find(w, 1, true) then return true end
	end
	return false
end

function C:IsLure(id, name)
	if not id then return false end
	if LURE_IDS[id] then return true end
	local info = self.char and self.char.items[id]
	name = (C.ItemCached(id) and C.ItemName(id)) or name or (info and info.name)
	if IsLureName(name) then return true end
	local t = UseText(id)
	return t ~= nil and t:lower():find("fishing pole", 1, true) ~= nil
end

-- For the Potion slot: a potion by its name (rage, protection, stoneshield, healing...), or by its
-- type unless it gives a long buff (Winterfall Firewater goes with the elixirs). Unless you put it
-- in another kind of slot yourself.
function C:IsPotionItem(id)
	if not id then return false end
	local info = self.char.items[id]
	if info and info.manual and info.cat then return info.cat == "potion" end
	local classID, sub = C.ItemClass(id)
	if classID ~= CLASS_CONSUMABLE then return false end
	local name = (C.ItemCached(id) and C.ItemName(id)) or (info and info.name)
	if IsPotionName(name) then return true end
	if sub ~= SUB_POTION or IsNotConsume(name) or IsElixirName(name) or IsFlaskName(name) then return false end
	local mins = BuffMinutes(id)
	return not (mins and mins >= (self.db.minDuration or 5))
end

-- A potion by type or name, whatever its buff (for tidying up what 1.7.0 saved).
local function IsRealPotion(id)
	local classID, sub = C.ItemClass(id)
	return classID == CLASS_CONSUMABLE and (sub == SUB_POTION or IsPotionName(C.ItemName(id)))
end

-- A guess from the item alone (for picking from your bags): food, flask, elixir, alcohol, weapon,
-- potion or nil.
function C:StaticCategory(id)
	local info = self.char.items[id]
	if info and info.cat and info.manual then return info.cat end
	if self:IsPotionItem(id) then return "potion" end
	if info and info.cat then return info.cat end
	local classID, sub = C.ItemClass(id)
	if classID ~= CLASS_CONSUMABLE and classID ~= CLASS_TRADE then return nil end
	local name = C.ItemName(id)
	if IsNotConsume(name) then return nil end
	if not C.ItemSpell(id) and not IsElixirName(name) then return nil end
	if (classID == CLASS_CONSUMABLE and sub == SUB_ENHANCE) or IsWeaponEnhanceName(name) or self:IsLure(id, name) then return "weapon" end
	if classID ~= CLASS_CONSUMABLE then return nil end
	local mins = BuffMinutes(id)
	if sub == SUB_FLASK or IsFlaskName(name) then return "flask" end
	if sub == SUB_ELIXIR or IsElixirName(name) then return "elixir" end
	local lasts = mins == nil or mins >= 1 -- not: healing potions, water, bandages
	if IsAlcoholName(name) then return lasts and "alcohol" or nil end
	if sub == SUB_FOOD or IsFeastName(name) or IsFoodText(UseText(id)) then return lasts and "food" or nil end
	if not lasts or (mins and mins < (self.db.minDuration or 5)) then return nil end
	return "elixir" -- jujus, scrolls, Zanza buffs, firewater...
end

function C:ItemFits(id, cat)
	if cat == "food" and self:IsPlainFood(id) then return false end
	return self:StaticCategory(id) == cat
end


---------------------------------------------------------------------------
-- Slots
---------------------------------------------------------------------------
function C:Remember(id, fields)
	local info = self.char.items[id] or {}
	for k, v in pairs(fields) do info[k] = v end
	info.name = C.ItemName(id)
	info.at = time()
	self.char.items[id] = info
	return info
end

function C:ElixirCount()
	return math.max(1, math.min(MAX_ELIXIRS, self.char.elixirs or 2))
end

function C:PotionCount()
	return math.max(1, math.min(MAX_POTIONS, self.char.potions or 1))
end

function C:GroupCount(group)
	if group == "potion" then return self:PotionCount() end
	return self:ElixirCount()
end

-- One of the slots you have (not an elixir or potion slot past how many you've set).
function C:SlotInUse(d)
	return not d.n or d.n <= self:GroupCount(d.group)
end

-- Every slot, in your order (shift-drag them about on the bar, or drag them in the window). Things get used in this
-- order, left to right, one per press of your key, except that food comes last (eating would stop)
-- and potions only go when you click them. Elixir and potion slots are always numbered left to right.
function C:FullOrder()
	local seen, list = {}, {}
	for _, k in ipairs(self.char.order or {}) do
		if C.SLOT_BY_KEY[k] and not seen[k] then
			seen[k] = true
			list[#list + 1] = k
		end
	end
	for i, d in ipairs(C.SLOTS) do -- one missing from your order goes after the one before it by default
		if not seen[d.key] then
			local pos, prev = 1, C.SLOTS[i - 1] and C.SLOTS[i - 1].key
			for j, k in ipairs(list) do
				if k == prev then pos = j + 1 end
			end
			table.insert(list, pos, d.key)
			seen[d.key] = true
		end
	end
	return list
end

-- The slots on the bar right now, in order.
function C:ActiveDefs()
	local list = {}
	for _, k in ipairs(self:FullOrder()) do
		local d = C.SLOT_BY_KEY[k]
		if self:SlotInUse(d) and (d.key ~= "offhand" or self:HasOffhandWeapon()) then list[#list + 1] = d end
	end
	return list
end

-- Moves a slot to where another one is; the ones between shift over. "shown": the slots as you see
-- them (the bar's by default). Elixir and potion slots stay numbered left to right, so their items
-- move instead (and the ones past how many you've set stay right after the last one you have).
-- Returns true when something moved.
function C:MoveSlot(from, to, shown)
	if from == to then return false end
	if InCombatLockdown() then
		self:Say("order", "Can't rearrange the bar in combat.")
		return false
	end
	local active = {}
	for _, d in ipairs(shown or self:ActiveDefs()) do active[#active + 1] = d.key end
	local fi, ti
	for i, k in ipairs(active) do
		if k == from then fi = i end
		if k == to then ti = i end
	end
	if not (fi and ti) then return false end
	table.remove(active, fi)
	table.insert(active, ti, from)
	-- Slots not on the bar keep their place after the slot before them (the off hand after your
	-- weapon); numbered slots past how many you have go after the last one of theirs you have.
	local on, after, anchor = {}, {}, "^"
	for _, k in ipairs(active) do on[k] = true end
	for _, k in ipairs(self:FullOrder()) do
		if on[k] then
			anchor = k
		elseif not C.SLOT_BY_KEY[k].n then
			after[anchor] = after[anchor] or {}
			table.insert(after[anchor], k)
		end
	end
	local spare, last = {}, {}
	for group, max in pairs(GROUP_MAX) do
		spare[group] = {}
		for i = self:GroupCount(group) + 1, max do table.insert(spare[group], C.GroupKey(group, i)) end
	end
	for _, k in ipairs(active) do
		local d = C.SLOT_BY_KEY[k]
		if d.n then last[d.group] = k end
	end
	local order = {}
	local function add(list)
		for _, k in ipairs(list or {}) do order[#order + 1] = k end
	end
	add(after["^"])
	for _, k in ipairs(active) do
		order[#order + 1] = k
		add(after[k])
		local d = C.SLOT_BY_KEY[k]
		if d.n and last[d.group] == k then add(spare[d.group]) end
	end
	-- Number the elixir and potion slots left to right again, moving what's in them along.
	local slots, pending, prev = self.char.slots, self.pending, self.prevStatus
	local old = {}
	for _, k in ipairs(order) do
		if C.SLOT_BY_KEY[k].n then old[k] = { slot = slots[k], pending = pending[k], prev = prev[k] } end
	end
	local count = {}
	for i, k in ipairs(order) do
		local d = C.SLOT_BY_KEY[k]
		if d.n then
			count[d.group] = (count[d.group] or 0) + 1
			local nk = C.GroupKey(d.group, count[d.group])
			slots[nk], pending[nk], prev[nk] = old[k].slot, old[k].pending, old[k].prev
			order[i] = nk
		end
	end
	self.char.order = order
	if self.ForgetKept then self:ForgetKept() end
	self:MarkDirty()
	return true
end

-- The slots the window lists: the bar's, and the off hand even without a weapon there.
function C:WindowDefs()
	local list = {}
	for _, k in ipairs(self:FullOrder()) do
		local d = C.SLOT_BY_KEY[k]
		if self:SlotInUse(d) then list[#list + 1] = d end
	end
	return list
end

function C:ResetOrder()
	self.char.order = nil
	self:MarkDirty()
end

function C:ItemLabel(id)
	return C.ItemName(id)
end

-- "Flask of the Titans", "Brilliant Wizard Oil (off hand)"
function C:SlotItemName(key, id)
	local slot = self.char.slots[key]
	id = id or (slot and slot.item)
	if not id then return C.SLOT_BY_KEY[key].label end
	return C.ItemName(id) .. (C.WHERE[key] or "")
end

-- Eating and drinking: the short buff while you sit, never the food's own.
local EATING = { Food = true, Drink = true, ["Food & Drink"] = true, Refreshment = true }

-- Named like an elixir, flask, potion or drink: never a food's buff.
local function DrinkShaped(name)
	return IsElixirName(name) or IsFlaskName(name) or IsPotionName(name) or IsAlcoholName(name)
end

-- What counts as a slot's buff: the one you picked for it (right-click > Buff it gives), or else
-- the buff its item's use casts (that spell, or a buff of its name) and a buff named like the item;
-- for Food also Well Fed. Returns a set of names, and the use spell (nil when only names count).
function C:SlotBuffs(def, slot)
	local names = {}
	local id = slot and slot.item
	if not id or def.cat == "weapon" then return names, nil end
	if slot.buff then
		names[slot.buff] = true
		return names, nil
	end
	local spellID, spellName = C.ItemSpell(id)
	if spellName and not EATING[spellName] then names[spellName] = true end
	local info = self.char.items[id]
	local itemName = (C.ItemCached(id) and C.ItemName(id)) or (info and info.name)
	if itemName then names[itemName] = true end
	if def.cat == "food" then
		for name in pairs(names) do
			if DrinkShaped(name) then names[name] = nil end
		end
		names[WellFedName()] = true
	end
	return names, spellID
end

-- Buffs your other slots' items give (Food never counts one of those as its own).
local function OthersBuffs(self, def)
	local other = {}
	for _, d in ipairs(C.SLOTS) do
		local s = d.key ~= def.key and d.cat ~= "food" and self.char.slots[d.key]
		if s and s.item then
			for n in pairs((self:SlotBuffs(d, s))) do other[n] = true end
		end
	end
	return other
end

-- The slot's buff on you (the one with the most time left), and its name.
local function FindSlotAura(self, def, slot)
	if not (slot and slot.item) then return nil end
	local names, spellID = self:SlotBuffs(def, slot)
	local food = def.cat == "food" and not slot.buff
	local other = food and OthersBuffs(self, def)
	local best, bestName
	for name, a in pairs(auras) do
		local match = names[name] or (spellID ~= nil and a.spellId == spellID)
			or (food and name:find("^Increased [%a ]+$") ~= nil) -- Grilled Squid's Increased Agility
		-- Food: never the short buff while you eat, nor an elixir's, nor another slot's.
		if match and food and ((a.dur and a.dur > 0 and a.dur <= 60) or EATING[name] or DrinkShaped(name) or other[name]) then
			match = false
		end
		if match and (not best or a.remaining > best.remaining) then best, bestName = a, name end
	end
	return best, bestName
end

-- For tooltips: what counts as this slot's buff, in words (nil for an empty slot or a weapon).
-- "own": its item's own, even when you've picked another.
function C:SlotBuffText(key, own)
	local def, slot = C.SLOT_BY_KEY[key], self.char.slots[key]
	if not (def and slot and slot.item) or def.cat == "weapon" then return nil end
	if slot.buff and not own then return slot.buff .. " (picked by you)" end
	local names, list = self:SlotBuffs(def, { item = slot.item }), {}
	for n in pairs(names) do
		if n ~= WellFedName() then list[#list + 1] = n end
	end
	table.sort(list)
	if def.cat == "food" then
		table.insert(list, 1, WellFedName())
		list[#list + 1] = "an \"Increased ...\" food buff"
	end
	return table.concat(list, " or ")
end

-- Puts an item in a slot (nil clears it). Only you do: nothing you use changes a slot.
function C:Assign(key, id)
	local def = C.SLOT_BY_KEY[key]
	if not def then return end
	if not id then
		self.char.slots[key] = nil
	else
		self:Remember(id, { cat = def.cat, manual = true })
		-- An item sits in one elixir (or potion) slot only.
		if def.group then
			for i = 1, GROUP_MAX[def.group] do
				local k = C.GroupKey(def.group, i)
				if k ~= key and self.char.slots[k] and self.char.slots[k].item == id then self.char.slots[k] = nil end
			end
		end
		local old = self.char.slots[key]
		-- The buff you picked stays with the item it was picked for.
		self.char.slots[key] = { item = id, buff = (old and old.item == id) and old.buff or nil, at = time() }
	end
	self.pending[key], self.prevStatus[key] = nil, nil
	if self.used then self.used[key] = nil end
	self:MarkDirty()
end

-- The buff that counts for a slot, picked by you (nil: back to its item's own).
function C:SetSlotBuff(key, name)
	local s = self.char.slots[key]
	if not (s and s.item) then return end
	s.buff = name
	self.pending[key], self.prevStatus[key] = nil, nil
	if self.used then self.used[key] = nil end
	self:MarkDirty()
end

-- Your timed buffs right now, by name, to pick a slot's from; nil while they can't be read (combat).
function C:BuffChoices()
	if not self:ScanAuras() then return nil end
	local list = {}
	for name, a in pairs(auras) do
		if not EATING[name] and a.dur and a.dur > 0 then list[#list + 1] = name end
	end
	table.sort(list)
	return list
end

-- Sitting eating, just after your key (or a click) had you eat: the food's buff is on its way.
function C:IsEating()
	-- A cached eating aura can survive the entire fight after an interruption.
	local now = GetTime()
	if InCombatLockdown() or not self.auraReadAt or now - self.auraReadAt > 35 then return false end
	local s = self.char.slots.food
	local sp = s and s.item and C.ItemSpell(s.item)
	local exp = sp and spellsUp[sp]
	if exp and (exp == 0 or exp > now) then return true end
	if now - (self.ateAt or -100) > 35 then return false end
	for name in pairs(EATING) do
		local a = auras[name]
		if a and (not a.exp or a.exp == 0 or a.exp > now) then return true end
	end
	return false
end

-- Seconds an item takes to use (0 when instant). Weapon oils and stones always take a while.
function C:ItemCast(id, cat)
	local sp = id and C.ItemSpell(id)
	local t = (sp and C.SpellCastTime(sp)) or 0
	if cat == "weapon" and t <= 0 then t = 3 end
	return t
end

local function Up(st) return st.status == "up" or st.status == "soon" end

-- Display stages are independent of the user's refresh setting and click rules.
local function timerStage(left, duration)
	local yellow, orange = 600, 300
	if duration and duration > 0 and duration <= yellow then
		yellow, orange = duration / 2, duration / 4
	end
	if left <= orange then return "low" end
	if left <= yellow then return "soon" end
	return "up"
end

---------------------------------------------------------------------------
-- Where each slot stands
---------------------------------------------------------------------------

-- The item to use for a slot: its own, while you have any (never another in its place).
function C:PickItem(def, slot, counts)
	local id = slot and slot.item
	if not id then return nil, 0 end
	local n = counts and counts[id] or C.Count(id)
	if counts then counts[id] = n end
	if n > 0 then return id, n end
	return nil, 0
end

-- A potion is never "missing": it's up (its buff is on), ready, on cooldown, or you're out.
local function PotionState(self, st, now)
	local a, name = FindSlotAura(self, st.def, st.slot)
	st.buff, st.buffName = a, name
	local left = a and (((a.exp == nil or a.exp == 0) and HUGE) or (a.exp - now)) or nil
	if left and left <= 0 then left = nil end
	st.left = left
	if not st.assigned then
		st.status, st.why = "na", "nothing in this slot"
		return st
	end
	local cd = st.item and C.ItemCooldown(st.item)
	if cd and cd > 0 then st.cd = cd end
	if left then
		st.status = "up"
	elseif (self.pending[st.key] or 0) > now then
		st.status = "pending"
	elseif st.cd then
		st.status = "cooldown"
	else
		st.status = "ready"
		st.out = st.item == nil or nil
	end
	return st
end

-- { def, key, slot, status = up | soon | missing | pending | na (potion: ready | cooldown),
--   left, item, count, out, assigned, why, cd }
function C:SlotState(def, now, warn, counts)
	local slot = self.char.slots[def.key]
	local st = { def = def, key = def.key, slot = slot, assigned = (slot and slot.item) ~= nil }
	if st.assigned then st.item, st.count = self:PickItem(def, slot, counts) end
	if def.cat == "potion" then return PotionState(self, st, now) end
	local left
	if def.cat == "weapon" then
		local w = weapons[def.inv]
		if st.assigned and self:IsLure(slot.item) then
			-- A lure counts only while you hold your fishing pole.
			if not IsPole(w.item) then
				st.status, st.why = "na", "no fishing pole in hand"
				return st
			end
		elseif not IsWeapon(w.item) then
			st.status, st.why = "na", "no weapon there"
			return st
		elseif def.inv == SLOT_MH and IsPole(w.item) then
			st.status, st.why = "na", "fishing pole"
			return st
		end
		if not st.assigned then -- an enchant on the weapon is nothing to you until you pick its item
			st.status, st.why = "na", "nothing in this slot"
			return st
		end
		if w.exp then left = (w.exp >= HUGE) and HUGE or (w.exp - now) end
	else
		local a, name = FindSlotAura(self, def, slot)
		if a then left = (a.exp == nil or a.exp == 0) and HUGE or (a.exp - now) end
		st.buff, st.buffName = a, name
	end
	if left and left <= 0 then left = nil end
	st.left = left
	if left then
		-- A buff no longer than the warning time (a 10-minute juju with Warn at 10) runs out in its
		-- last quarter, so it isn't "running out" (and taken again) from the moment it goes on.
		local w = warn
		if st.buff and st.buff.dur and st.buff.dur > 0 and st.buff.dur <= warn then w = st.buff.dur / 4 end
		st.status = (left < w) and "soon" or "up"
		st.stage = timerStage(left, st.buff and st.buff.dur)
		if st.buff and not st.buff.exp then st.stage = "unknown" end
	else
		st.status = st.assigned and "missing" or "na"
	end
	if not st.assigned then
		if st.status == "na" then st.why = "nothing in this slot" end
		return st
	end
	if st.status ~= "up" then
		if (self.pending[def.key] or 0) > now or (def.cat == "food" and self:IsEating()) then
			st.status = "pending"
			st.stage = nil
		elseif not st.item then
			st.out = true
		end
	end
	return st
end

function C:StateFor(key)
	for _, st in ipairs(self.states) do
		if st.key == key then return st end
	end
	return nil
end

-- Your key uses one thing per press, then waits a moment (this many seconds, or until a cast is
-- done), so pressing it fast can't run ahead of what's going on.
C.KEY_GAP = 1

-- Everything your key would use, in the order it uses them, one per press: bar order, except that
-- food comes last (using anything after you sit down to eat stops you eating). Never a potion:
-- those go only when you click their icons.
function C:Queue()
	local q, food = {}, nil
	for _, st in ipairs(self.states) do
		if st.def.cat ~= "potion" and (st.status == "missing" or st.status == "soon") and st.item then
			if st.def.cat == "food" then
				food = food or st
			else
				q[#q + 1] = st
			end
		end
	end
	if food then q[#q + 1] = food end
	return q
end

-- Seconds until your key can use the next thing (0: now).
function C:KeyWait()
	return math.max(0, (self.keyReadyAt or 0) - GetTime())
end

-- What this press uses: the next one in the queue (a list of one, or empty), and, when there is a
-- next one but it has to wait, why: "wait" (a moment after the last press) or "busy" (you're casting
-- or eating, and using anything now would stop that).
function C:Plan()
	if InCombatLockdown() or flag(UnitIsDeadOrGhost, false, "player") then return {} end
	local q = self:Queue()
	if not q[1] then return {} end
	if safe(UnitCastingInfo, "player") ~= nil or safe(UnitChannelInfo, "player") ~= nil or self:IsEating() then
		return {}, "busy"
	end
	if self:KeyWait() > 0 then return {}, "wait" end
	return { q[1] }
end

-- After your key used something: the next press waits KEY_GAP seconds (until its cast is done,
-- for one with a cast). Returns how long.
function C:KeyUsed(list)
	local gap = C.KEY_GAP
	for _, st in ipairs(list) do
		if st.def.cat ~= "food" then gap = math.max(gap, self:ItemCast(st.item, st.def.cat) + 0.5) end
	end
	self.keyReadyAt = GetTime() + gap
	return gap
end

-- The status tooltip lists only slots needing attention, even when all timers are visible.
function C:NeedsAttention(st)
	if not (st and st.assigned) then return false end
	if st.def.cat == "potion" then return true end
	return st.status == "missing" or st.status == "soon" or st.status == "pending"
		or (st.stage ~= nil and st.stage ~= "up")
end

-- A click on an icon: that slot's item on its own (a refresh before it runs out, or a potion). While its buff is up with time to spare, only when forced (ctrl-click), so
-- a stray click doesn't waste one. Returns the slot state to use, or nil and why not (nil and nothing
-- to say while it's already on its way); when only "it's up" stands in the way, the state comes third.
function C:SlotUse(key, force)
	if InCombatLockdown() then return nil end
	if flag(UnitIsDeadOrGhost, false, "player") then return nil, "Can't use anything while you're dead." end
	local st = self:StateFor(key)
	if not st then return nil, "That slot isn't on the bar right now." end
	if not st.assigned then
		return nil, st.def.label .. " slot is empty: right-click it to pick one."
	end
	if st.status == "na" then return nil, st.def.label .. ": nothing to do (" .. (st.why or "nothing there") .. ")." end
	-- On its way (just used, even on a slot that's up): a double-click mustn't use two.
	if st.status == "pending" or (self.pending[key] or 0) > GetTime() then return nil end
	if not st.item then return nil, "|cffff6060No " .. C.ItemName(st.slot.item) .. " left in your bags.|r" end
	if st.cd then return nil, C.ItemName(st.item) .. " is on cooldown (" .. C.FmtLong(st.cd) .. ")." end
	if st.status == "up" and not force then
		local name = st.buffName or C.ItemName(st.item)
		local left = (st.left and st.left < HUGE) and (" (" .. C.FmtLong(st.left) .. " left)") or ""
		return nil, name .. " is still up" .. left .. ". Ctrl-click to use one anyway.", st
	end
	return st
end

---------------------------------------------------------------------------
-- Buffs knocking each other off
---------------------------------------------------------------------------
-- Which buffs knock which off isn't known ahead of time, and nothing here changes what your key
-- does. But when one of your slots' buffs goes away early just as another slot's goes on (or right
-- after it went on, in the same press), you're told: on screen, in chat and in its icon's tooltip.

-- Kinds whose use is followed up (did its buff turn up, or was it knocked off at once?).
local FOLLOW_UP = { elixir = true, flask = true, alcohol = true }

-- A slot's item just used (your key, a click, or from your bags), by item: when, and in what order.
-- "pressed": your key or a click; "cast": the game says it was used. A press and the use it made
-- are one use, whichever is seen first.
local useSeq = 0
function C:NoteUse(item, cast)
	local now = GetTime()
	self.usedAt = self.usedAt or {}
	local r = self.usedAt[item]
	if r and now - r.at < 6 then
		if cast and r.pressed and not r.cast then
			r.cast = true
			return r
		elseif not cast and r.cast and not r.pressed and now - r.at < 1 then
			r.pressed = true
			return r
		end
	end
	useSeq = useSeq + 1
	r = { at = now, seq = useSeq, cast = cast or nil, pressed = (not cast) or nil }
	self.usedAt[item] = r
	return r
end

-- For tooltips: "Knocked off by X 3m 10s ago." (nil when nothing did, or it's back up).
function C:KnockNote(key)
	local s = self.char.slots[key]
	local k = s and s.item and self.knockedBy and self.knockedBy[s.item]
	if not k then return nil end
	return "Knocked off by " .. k.by .. " " .. C.FmtLong(GetTime() - k.at) .. " ago."
end

-- Says it, every time (it cost you one): "<by> knocked <them> off you", and what to do about it.
-- gone: { { st =, had = seconds it had left (nil: it had only just gone on) } }
-- by: { { name =, key = (the slot, when it's one of yours) } }
function C:SayKnock(gone, by)
	local now = GetTime()
	self.knockedBy, self.knockSeen, self.knockSaid = self.knockedBy or {}, self.knockSeen or {}, self.knockSaid or {}
	local byNames, names = {}, {}
	for _, b in ipairs(by) do byNames[#byNames + 1] = b.name end
	local byText = table.concat(byNames, " or ")
	local putBack = false
	for _, v in ipairs(gone) do
		names[#names + 1] = self:SlotItemName(v.st.key)
		self.knockedBy[v.st.slot.item] = { by = byText, at = now }
		self.pending[v.st.key] = nil -- not on its way: gone (red now, and your key's to use again)
		if v.st.item and v.st.def.cat ~= "potion" then putBack = true end
	end
	local what = byText .. " knocked " .. table.concat(names, " and ") .. " off you"
	if now - (self.knockSaid[what] or 0) < 2.5 then return end
	self.knockSaid[what] = now
	local v, k = gone[1], by[1]
	local detail = ""
	if #gone == 1 then
		detail = v.had and (" (it had " .. C.FmtLong(v.had) .. " left)") or " right after it went on"
	end
	local tip = ""
	if #by > 1 then
		tip = "Use them one at a time (click their icons) to see which. "
	elseif #gone == 1 and k.key then
		local ks, vItem = self.char.slots[k.key], v.st.slot.item
		local kItem = ks and ks.item
		local kDef = C.SLOT_BY_KEY[k.key]
		if kItem and self.knockSeen[vItem .. ">" .. kItem] then
			tip = "They knock each other off either way round, so they don't stack: keep just one of them in your slots. "
		elseif kItem and FOLLOW_UP[kDef.cat] and FOLLOW_UP[v.st.def.cat] then
			-- Your key puts these on in bar order: the one that knocks the other off has to go first.
			local pos = {}
			for i, st in ipairs(self.states or {}) do pos[st.key] = i end
			if (pos[v.st.key] or 0) < (pos[k.key] or 0) then
				tip = "Your key uses " .. names[1] .. " first: shift-drag " .. k.name .. " left of it on the bar. "
			end
		end
		if kItem then self.knockSeen[kItem .. ">" .. vItem] = true end
	end
	local rest = (tip .. (putBack and self:PressHint() or "")):gsub("%s+$", "")
	self:Print("|cffff9933%s|r%s.%s", what, detail, rest ~= "" and (" " .. rest) or "")
	local ui = _G.UIErrorsFrame
	if ui and ui.AddMessage then pcall(ui.AddMessage, ui, what .. ".", 1, 0.6, 0.2) end
	if self.Flash then self:Flash(6) end
end

-- What took buffs off just now: another slot's buff that went on (or was put on again) since the
-- last reading; or else another slot's item used just now (its buff may go by a name the slot
-- doesn't know); or else some other buff that just went on you (a class buff over a scroll, say).
local function KnockersNow(self, list, gone, since)
	local skip, by, used = {}, {}, {}
	for _, v in ipairs(gone) do skip[v.st.key] = true end
	for _, o in ipairs(list) do
		if o.assigned and not skip[o.key] and o.def.cat ~= "weapon" then
			local r = self.usedAt and self.usedAt[o.slot.item]
			if Up(o) and o.buff and (o.buff.changedAt or 0) > since then
				by[#by + 1] = { key = o.key, name = self:SlotItemName(o.key) }
			elseif r and r.cast and r.at > since - 1 then
				used[#used + 1] = { key = o.key, name = self:SlotItemName(o.key) }
			end
		end
	end
	if #by == 0 then by = used end
	if #by == 0 then
		local theirs = {}
		for _, o in ipairs(list) do
			if o.buffName then theirs[o.buffName] = true end
		end
		for name, a in pairs(auras) do
			if (a.changedAt or 0) > since and not theirs[name] and not EATING[name] and a.dur and a.dur > 0 then
				by[#by + 1] = { name = name }
			end
		end
		table.sort(by, function(x, y) return x.name < y.name end)
	end
	return by
end

-- Your other slots' items used after this one (in the same press, or just after): what knocked its
-- buff off before it was ever seen.
local function UsedAfter(self, list, key, u)
	local by = {}
	for _, o in ipairs(list) do
		local r = o.assigned and o.key ~= key and o.def.cat ~= "weapon" and o.slot.item ~= u.item
			and self.usedAt and self.usedAt[o.slot.item]
		if r and r.seq > (u.seq or 0) and r.at - u.at < 10 and (r.cast or Up(o)) then
			by[#by + 1] = { key = o.key, name = self:SlotItemName(o.key) }
		end
	end
	return by
end

-- After a press: these count as on their way for a moment, so a second press can't use them twice.
function C:MarkPending(list)
	local now = GetTime()
	self.used = self.used or {}
	for _, st in ipairs(list) do
		local cast = self:ItemCast(st.item, st.def.cat)
		local hold = 2
		if st.def.cat == "food" then
			hold = 4
			self.ateAt = now
		elseif cast > 0 then
			hold = cast + 2.5
		end
		self.pending[st.key] = now + hold
		local r = st.def.cat ~= "weapon" and self:NoteUse(st.item)
		local u = self.used[st.key]
		if u and r and u.seq == r.seq then
			u.wait = math.max(u.wait, hold + 2) -- its use was seen first
		elseif FOLLOW_UP[st.def.cat] then
			self.used[st.key] = { item = st.item, count = st.count, at = now, seq = r and r.seq, wait = hold + 2 }
		end
	end
	self:MarkDirty()
end

-- An elixir, flask or drink you just used whose buff didn't turn up under any name its slot knows.
-- If another slot's item was used right after it, that knocked it off: said every time. Otherwise
-- said once, so you can sort it out (or the slot stays red and your key keeps using them): either
-- it gave a buff by another name (one turned up that's no slot's: pick it), or something knocked it
-- off (or it didn't take).
function C:CheckUnmatched(list, now)
	local used = self.used
	if not used then return end
	local theirs -- buffs that are some slot's
	for _, st in ipairs(list) do
		local u = used[st.key]
		if u then
			if Up(st) or not st.assigned or st.slot.item ~= u.item or now - u.at > 60 then
				used[st.key] = nil
			elseif now - u.at >= u.wait and st.status == "missing" then
				used[st.key] = nil
				self.unmatched = self.unmatched or {}
				local took = u.cast or (u.count and st.count < u.count)
				local by = took and UsedAfter(self, list, st.key, u) or {}
				if #by > 0 then
					self:SayKnock({ { st = st } }, by)
				elseif took and not self.unmatched[u.item] then
					self.unmatched[u.item] = true
					if not theirs then
						theirs = {}
						for _, o in ipairs(list) do
							if o.buffName then theirs[o.buffName] = true end
						end
					end
					local new = {}
					for name, a in pairs(auras) do
						if (a.changedAt or 0) >= u.at - 0.5 and not theirs[name] and not EATING[name] and a.dur and a.dur > 0
							and a.mine ~= false then
							new[#new + 1] = name
						end
					end
					table.sort(new)
					local item = C.ItemName(u.item)
					if #new > 0 then
						self:Print("|cffffd200%s was used and %s turned up, but Consumeration doesn't know that as its buff, so its " ..
							"slot still shows as missing.|r If it is, right-click its icon > Buff it gives > %s.",
							item, table.concat(new, " and ", 1, math.min(2, #new)), new[1])
					else
						self:Print("|cffffd200%s was used, but its buff isn't on you.|r If something used after it knocked it off, " ..
							"move that one further left on the bar so it goes on first. If its buff goes by another name, " ..
							"right-click its icon > Buff it gives.", item)
					end
				end
			end
		end
	end
end

function C:InContext()
	local mode = self.db.show
	if mode == "always" then return true end
	if mode == "never" then return false end
	local _, instType = safe(IsInInstance)
	if mode == "group" then
		return flag(IsInGroup, false) or instType == "party" or instType == "raid"
	end
	return flag(IsInRaid, false) or instType == "raid"
end

function C:Evaluate()
	if not self.char or self.leavingWorld then return end
	local now = GetTime()
	local fresh = self:ScanAuras()
	self:ScanWeapons()
	local warn = (self.db.warn or 5) * 60
	local list, counts = {}, {}
	for _, def in ipairs(self:ActiveDefs()) do list[#list + 1] = self:SlotState(def, now, warn, counts) end
	self.states = list
	-- Keep the last confirmed status until both buffs and bags have had time
	-- to load. A real expiry during the transfer still gets reported once.
	if fresh and now >= (self.zoneReadyAt or 0) then
		self:CheckTransitions(list, now)
		self:CheckUnmatched(list, now)
	end
	self.lastEval = now
	if self.UpdateUI then self:UpdateUI() end
end

---------------------------------------------------------------------------
-- Reminders in chat
---------------------------------------------------------------------------

-- Something you had on just went (only noticed out of combat, so things that ran out
-- during a fight are called out once it's over). Gone with time still on it, just as something
-- else went on: knocked off, and said so (see SayKnock). Only between two readings close together
-- (none across a fight, a loading screen or dying).
function C:CheckTransitions(list, now)
	local dead = flag(UnitIsDeadOrGhost, false, "player")
	local since, had = self.readAt, self.readLeft or {}
	local recent = since and now and now - since <= 3 and not dead
	local wore, usable, gone = {}, false, {}
	self.knockedBy = self.knockedBy or {}
	for _, st in ipairs(list) do
		local prev = self.prevStatus[st.key]
		local item = st.assigned and st.slot.item
		if item and Up(st) then self.knockedBy[item] = nil end
		if item and (prev == "up" or prev == "soon") and not Up(st) then
			-- (Not one used again just now: its buff may go off and on again as it's renewed.)
			local r = self.usedAt and self.usedAt[item]
			local renewing = r and since and r.at > since
			local left = recent and not renewing and st.def.cat ~= "weapon" and had[item] and had[item] - (now - since)
			if left and left > 5 then
				gone[#gone + 1] = { st = st, had = left }
			elseif st.status == "missing" then
				wore[#wore + 1] = self:SlotItemName(st.key)
				if st.item then usable = true end
			end
		end
		self.prevStatus[st.key] = st.status
	end
	if #gone > 0 then
		local by = KnockersNow(self, list, gone, since)
		if #by > 0 then
			self:SayKnock(gone, by)
		else -- gone early with nothing going on (you clicked it off, say): as if it wore off
			for _, v in ipairs(gone) do
				if v.st.status == "missing" then
					wore[#wore + 1] = self:SlotItemName(v.st.key)
					if v.st.item then usable = true end
				end
			end
		end
	end
	self.readAt, self.readLeft = now, {}
	for _, st in ipairs(list) do
		if st.assigned and Up(st) and st.left then self.readLeft[st.slot.item] = st.left end
	end
	if #wore == 0 or dead or not self.db.chat or not self:InContext() then return end
	local msg = table.concat(wore, ", ") .. " wore off."
	if usable then
		msg = msg .. " " .. self:PressHint()
	else
		msg = msg .. " |cffff6060None left in your bags.|r"
	end
	self:Print(msg)
	if self.Flash then self:Flash(4) end
end

-- "Missing: ... Press X." Returns true if it said anything.
function C:ReportMissing(reason, force)
	if not self.db.chat and not force then return false end
	local need, out = {}, {}
	for _, st in ipairs(self.states) do
		if st.assigned and (st.status == "missing" or st.status == "soon") then
			if st.item then
				need[#need + 1] = self:SlotItemName(st.key)
			else
				out[#out + 1] = self:SlotItemName(st.key)
			end
		end
	end
	if #need == 0 and #out == 0 then return false end
	local now = GetTime()
	if not force and now - (self.lastReport or 0) < 8 then return false end
	self.lastReport = now
	local parts = {}
	if reason then parts[#parts + 1] = reason end
	if #need > 0 then
		parts[#parts + 1] = "Missing: " .. table.concat(need, ", ") .. "."
		parts[#parts + 1] = self:PressHint()
	end
	if #out > 0 then parts[#parts + 1] = "|cffff6060Out of " .. table.concat(out, ", ") .. ".|r" end
	self:Print(table.concat(parts, " "))
	return true
end

-- One line per slot state, for chat.
function C:StateText(st)
	if st.status == "na" then return "|cff888888" .. (st.why or "nothing") .. "|r" end
	if st.stage == "unknown" then return "|cffaaaaaatimer unknown|r" end
	if st.stage == "low" or st.stage == "soon" then
		local color = st.stage == "low" and "|cffff8000" or "|cffffd200"
		return color .. C.FmtShort(math.ceil(st.left)) .. " left|r" .. (st.out and " (none in bags)" or "")
	end
	if st.out then return "|cffff4040none in bags|r" end
	if Up(st) then return "|cff33ff33" .. (st.left >= HUGE and "up" or C.FmtShort(st.left)) .. "|r" end
	if st.status == "pending" then return "|cffffd200on its way|r" end
	if st.status == "ready" then return "|cff4da6ffready|r" end
	if st.status == "cooldown" then return "|cff999999cooldown " .. C.FmtShort(st.cd) .. "|r" end
	return "|cffff4040missing|r"
end

-- /cons status: where everything stands, in one line.
function C:PrintStatus()
	pcall(self.Evaluate, self)
	local parts = {}
	for _, st in ipairs(self.states) do
		if st.assigned then
			parts[#parts + 1] = st.def.label .. ": " .. C.ItemName(st.slot.item) .. " " .. self:StateText(st)
		elseif st.status ~= "na" then
			parts[#parts + 1] = st.def.label .. ": " .. self:StateText(st)
		end
	end
	if #parts == 0 then
		self:Print("Nothing in your slots yet: right-click an icon on the bar (or type /cons) to pick them.")
	else
		self:Print(table.concat(parts, ", "))
	end
end

local function BackOnFeet(self)
	C_Timer.After(1.5, function()
		if flag(UnitIsDeadOrGhost, false, "player") then return end
		pcall(self.Evaluate, self)
		if self:InContext() and self:ReportMissing("Back on your feet.") and self.Flash then self:Flash(6) end
	end)
end

function C:InitTracker()
	self:ScanWeapons()
	self.wasInRaid = false -- logging in (or reloading) inside a raid gets a reminder too
	local char = self.char
	if (char.schema or 2) < 3 then
		self:MigratePotions()
		char.schema = 3
	end
	if char.schema < 5 then
		self:RepairLures()
		char.schema = 5
	end
	if char.schema < 6 then
		self:RepairPrePull()
		char.schema = 6
	end
	if char.schema < 7 then
		self:ManualOnly()
		char.schema = 7
	end
end

-- 1.11 picks nothing by itself: forget what earlier versions learned from what you used (the buffs
-- they took for each item, and items you never picked yourself). Your slots keep their items, but
-- for anything an earlier version wrongly left in the Food slot.
function C:ManualOnly()
	local char = self.char
	for id, info in pairs(char.items) do
		if type(info) == "table" and info.manual and not (info.cat == "food" and self:IsPlainFood(id)) then
			info.aura, info.spellId, info.eat, info.cast = nil, nil, nil, nil
		else
			char.items[id] = nil
		end
	end
	-- Left in the Food slot by an earlier version's mistake: an elixir (or flask, or potion), or a
	-- food that gives no buff.
	local f = char.slots.food
	if type(f) == "table" and f.item then
		local info = char.items[f.item]
		local name = (C.ItemCached(f.item) and C.ItemName(f.item)) or (info and info.name)
		local notFood = IsElixirName(name) or IsFlaskName(name) or IsPotionName(name) or (info and info.cat and info.cat ~= "food")
		if notFood or self:IsPlainFood(f.item) then
			char.slots.food = nil
			if notFood and info and info.cat == "food" then char.items[f.item] = nil end
			self:Print(notFood and "%s isn't food, so it's out of the Food slot." or "%s gives no buff, so it's out of the Food slot.",
				C.ItemName(f.item))
		end
	end
	for key, s in pairs(char.slots) do
		local def = C.SLOT_BY_KEY[key]
		if def and type(s) == "table" and s.item then
			s.aura, s.spellId = nil, nil
			if not char.items[s.item] then
				char.items[s.item] = { cat = def.cat, manual = true, at = time(),
					name = C.ItemCached(s.item) and C.ItemName(s.item) or nil }
			end
		end
	end
	char.catAuras = nil
end

-- 1.7.0 had a Pre-pull slot for short buffs (Crystal Basilisk Spine). Gone again: forget it, and
-- forget anything taken for a potion that isn't one (and isn't in your Potion slot).
function C:RepairPrePull()
	local slots, items = self.char.slots, self.char.items
	slots.prepull = nil
	local inPotion = slots.potion and slots.potion.item
	for id, info in pairs(items) do
		if info.cat == "potion" and id ~= inPotion and not IsRealPotion(id) then items[id] = nil end
	end
end

-- Up to 1.6.1 a fishing lure could be picked as an elixir (its 10 minutes read like a buff). Lures
-- go on your fishing pole: the Weapon slot.
function C:RepairLures()
	local items, slots = self.char.items, self.char.slots
	for id, info in pairs(items) do
		if info.cat ~= "weapon" and self:IsLure(id, info.name) then
			local cats = self.char.catAuras
			if info.aura and cats and cats[info.cat] then cats[info.cat][info.aura] = nil end
			info.cat, info.aura, info.spellId, info.eat = "weapon", nil, nil, nil
		end
	end
	for _, d in ipairs(C.SLOTS) do
		local s = slots[d.key]
		if d.key ~= "weapon" and s and s.item and self:IsLure(s.item, items[s.item] and items[s.item].name) then
			slots[d.key] = nil
			local w = slots.weapon
			if not (w and w.item) then slots.weapon = { item = s.item, at = s.at } end
		end
	end
end

-- 1.2 gave potions a slot of their own: move any that were taken for elixirs.
function C:MigratePotions()
	for id, info in pairs(self.char.items) do
		if not info.manual and info.cat ~= "potion" and IsPotionName(info.name or C.ItemName(id)) then info.cat = "potion" end
	end
	local slots = self.char.slots
	for i = 1, MAX_ELIXIRS do
		local k = "elixir" .. i
		local s = slots[k]
		local info = s and s.item and self.char.items[s.item]
		if info and info.cat == "potion" then
			if not (slots.potion and slots.potion.item) then slots.potion = s end
			slots[k] = nil
		end
	end
end

-- 1.0 kept one slot per buff; sort those into the new slots.
function C:MigrateV1(old)
	local elixirs = 0
	local list = {}
	for key, s in pairs(old) do
		if type(s) == "table" and s.item then list[#list + 1] = { key = key, s = s } end
	end
	table.sort(list, function(a, b) return (a.s.order or 0) < (b.s.order or 0) end)
	for _, e in ipairs(list) do
		local s, key = e.s, e.key
		local name = s.names and s.names[s.item]
		local cat, slotKey
		if s.kind == "food" or key == "food" then
			cat, slotKey = "food", "food"
		elseif s.kind == "weapon" then
			cat, slotKey = "weapon", (key == "oh") and "offhand" or "weapon"
		else
			local _, sub = C.ItemClass(s.item)
			if sub == SUB_FLASK or IsFlaskName(name) or IsFlaskName(s.aura) then
				cat, slotKey = "flask", "flask"
			elseif IsAlcoholName(name) or sub == SUB_FOOD then
				cat, slotKey = "alcohol", "alcohol"
			elseif elixirs < MAX_ELIXIRS then
				cat = "elixir"
				elixirs = elixirs + 1
				slotKey = "elixir" .. elixirs
			end
		end
		if cat then
			self.char.items[s.item] = { cat = cat, aura = s.aura, spellId = s.spellId, cast = s.cast, name = name, at = time() }
			local cats = self.char.catAuras
			if s.aura and cats and cats[cat] then cats[cat][s.aura] = true end
			if slotKey then self.char.slots[slotKey] = { item = s.item, aura = s.aura, spellId = s.spellId, at = time() } end
		end
	end
	if elixirs > 2 then self.char.elixirs = elixirs end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
-- One of your slots' items used, however (your key, a click, your bags, an action bar): noted for a
-- few seconds, to tell what knocked what off. Nothing about slots is learned from it.
C:On("UNIT_SPELLCAST_SUCCEEDED", function(self, unit, _, spellID)
	if unit ~= "player" or not self.char or issecret(spellID) or type(spellID) ~= "number" then return end
	for _, def in ipairs(C.SLOTS) do
		local s = self.char.slots[def.key]
		if s and s.item and def.cat ~= "weapon" and C.ItemSpell(s.item) == spellID then
			local r = self:NoteUse(s.item, true)
			if FOLLOW_UP[def.cat] then
				self.used = self.used or {}
				local u = self.used[def.key]
				if u and u.item == s.item and r.seq == u.seq then
					u.cast = true
				else
					self.used[def.key] = { item = s.item, at = r.at, seq = r.seq, cast = true, wait = 4 }
				end
			end
		end
	end
	self:MarkDirty()
end, "player")
C:On("UNIT_AURA", function(self) self:MarkDirty() end, "player")
C:On("UNIT_INVENTORY_CHANGED", function(self) self:MarkDirty() end, "player")
C:On("PLAYER_EQUIPMENT_CHANGED", function(self, inv)
	-- Two different weapons can share an item ID.
	local w = not issecret(inv) and weapons[inv]
	if w then w.exp, w.read = nil, nil end
	self:MarkDirty()
end)
C:On("PLAYER_REGEN_DISABLED", function(self)
	self.pending.food, self.ateAt = nil, nil
end)
C:On("BAG_UPDATE_DELAYED", function(self) self:MarkDirty() end)
C:On("GET_ITEM_INFO_RECEIVED", function(self) self:MarkDirty() end)
C:On("GROUP_ROSTER_UPDATE", function(self) self:MarkDirty() end)
local function zoneChanged(self)
	self.zoneReadyAt = GetTime() + 3
	self.readAt = nil -- don't attribute losses across zones to another consumable
	self:MarkDirty()
end
C:On("ZONE_CHANGED_NEW_AREA", zoneChanged)
C:On("PLAYER_LEAVING_WORLD", function(self) self.leavingWorld = true end)
C:On("UNIT_SPELLCAST_STOP", function(self) self:MarkDirty() end, "player")
C:On("UNIT_SPELLCAST_CHANNEL_STOP", function(self) self:MarkDirty() end, "player")

C:On("PLAYER_ENTERING_WORLD", function(self)
	self.leavingWorld = nil
	zoneChanged(self)
	local _, instType = safe(IsInInstance)
	local inRaid = (instType == "raid")
	if inRaid and not self.wasInRaid then
		C_Timer.After(5, function()
			pcall(self.Evaluate, self)
			if self:InContext() and self:ReportMissing("Raid time.") and self.Flash then self:Flash(6) end
		end)
	end
	self.wasInRaid = inRaid
end)

C:On("PLAYER_ALIVE", BackOnFeet)   -- also fires on release; BackOnFeet ignores ghosts
C:On("PLAYER_UNGHOST", BackOnFeet)
C:On("PLAYER_DEAD", function(self) self:MarkDirty() end)

C:On("ENCOUNTER_END", function(self, _, _, _, _, success)
	if issecret(success) or success == 1 then return end
	C_Timer.After(3, function()
		if flag(UnitIsDeadOrGhost, false, "player") or InCombatLockdown() then return end
		pcall(self.Evaluate, self)
		if self:ReportMissing("Wipe.") and self.Flash then self:Flash(6) end
	end)
end)

C:On("READY_CHECK", function(self)
	if InCombatLockdown() then return end
	pcall(self.Evaluate, self)
	if self:ReportMissing("|cffff3333NOT READY|r -") then
		if self.Flash then self:Flash(8) end
		if self.db.sound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
	end
end)

---------------------------------------------------------------------------
-- /cons debug
---------------------------------------------------------------------------
function C:Debug()
	local out = function(s) self:Print("|cff999999debug|r " .. s) end
	local restricted = self:AurasRestricted()
	local fresh = self:ScanAuras()
	local n = 0
	for _ in pairs(auras) do n = n + 1 end
	out(string.format("v%s restricted=%s read=%s buffs=%d combat=%s", self.version, tostring(restricted),
		tostring(fresh), n, tostring(InCombatLockdown())))
	for _, inv in ipairs({ SLOT_MH, SLOT_OH }) do
		local w = weapons[inv]
		local left, known = TempEnchantLeft(inv)
		out(string.format("slot %d: item=%s enchant=%s (readable=%s) cached=%s", inv, tostring(w.item),
			left and C.FmtLong(left) or "none", tostring(known), w.exp and C.FmtLong(math.max(0, w.exp - GetTime())) or "none"))
	end
	out(string.format("eating=%s key=%s show=%s (%s) locked=%s elixir slots=%d potion slots=%d", tostring(self:IsEating()),
		tostring(self:KeyText()), tostring(self.db.show), self:InContext() and "showing here" or "not here",
		tostring(self.db.locked), self:ElixirCount(), self:PotionCount()))
	for _, st in ipairs(self.states) do
		local s = st.slot
		local sp = s and s.item and C.ItemSpell(s.item)
		out(string.format("%s: item=%s spell=%s counts=%s on=%s status=%s use=%s", st.key, s and tostring(s.item) or "-",
			tostring(sp), tostring(self:SlotBuffText(st.key) or "-"), tostring(st.buffName or "-"), tostring(st.status), tostring(st.item)))
	end
	local minDur = (self.db.minDuration or 5) * 60
	for name, a in pairs(auras) do
		if a.dur and a.dur >= minDur then
			out(string.format("buff: %s id=%s %s left, mine=%s", name, tostring(a.spellId),
				a.exp and a.exp > 0 and C.FmtLong(a.exp - GetTime()) or "no limit", tostring(a.mine)))
		end
	end
end
