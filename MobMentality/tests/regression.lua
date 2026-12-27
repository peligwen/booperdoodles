-- Offline regression tests. From the root of the repository run: lua MobMentality/tests/regression.lua
-- Simulates client events and APIs without connecting to the game.
if type(GetBuildInfo) == "function" then error("Offline tests only") end
local function noop() end

-- A hidden value: any attempt to compare, join, index, call or do maths with it raises an error.
local SECRET = {}
local function boom() error("touched a secret value", 2) end
for _, k in ipairs({ "__lt", "__le", "__concat", "__add", "__sub", "__mul", "__div", "__unm", "__index", "__newindex", "__call", "__tostring" }) do
	SECRET[k] = boom
end
local function secret() return setmetatable({}, SECRET) end
function issecretvalue(v) return type(v) == "table" and getmetatable(v) == SECRET end

---------------------------------------------------------------------------
-- A small world: units[token] = mob, with threat[member] = status
---------------------------------------------------------------------------
local now, inCombat, units, inRaid, hide = 100, false, {}, false, {}
GetTime = function() return now end
InCombatLockdown = function() return inCombat end
IsInInstance = function() return hide.place ~= nil, hide.place or "none" end
IsInRaid = function() return inRaid end
IsInGroup = function() return units.party1 ~= nil end
UnitExists = function(u) return units[u] ~= nil end
UnitCanAttack = function(_, u) return units[u].hostile == true end
UnitIsDead = function(u) return units[u] ~= nil and units[u].dead == true end
UnitAffectingCombat = function(u) return units[u].combat == true end
UnitName = function(u) if hide.name and units[u].hostile then return secret() end return units[u].name end
UnitGUID = function(u) if hide.guid and units[u].hostile then return secret() end return units[u].guid end
UnitHealth = function() return secret() end
UnitHealthMax = function() return secret() end
UnitGroupRolesAssigned = function(u) return units[u].role or "NONE" end
UnitIsUnit = function(a, b)
	if a ~= "target" and b ~= "target" and a ~= "player" and b ~= "player" and hide.guid then return nil end
	return units[a] ~= nil and units[a] == units[b]
end
UnitThreatSituation = function(member, u)
	if hide.threat then return secret() end
	return units[u].threat and units[u].threat[member]
end
local spells = { [1] = { name = "Smack", maxRange = 5 }, [2] = { name = "Zap", maxRange = 30 }, [3] = { name = "Hug", maxRange = 40, friendly = true } }
C_Spell = {
	GetSpellInfo = function(s) for id, i in pairs(spells) do if s == id or tostring(s):lower() == i.name:lower() then return i end end end,
	IsSpellHarmful = function(id) return not spells[id].friendly end,
	IsSpellInRange = function(s, u)
		if units[u].yards == nil then return nil end
		for id, i in pairs(spells) do if s == id or s == i.name then return units[u].yards <= i.maxRange end end
	end,
}
C_SpellBook = {
	GetNumSpellBookSkillLines = function() return 1 end,
	GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = 3 } end,
	GetSpellBookItemInfo = function(slot) return { spellID = 4 - slot } end, -- out of range order
}
wipe = function(t) for k in pairs(t) do t[k] = nil end end
SlashCmdList, UIParent = {}, {}
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) chat[#chat + 1] = s end }
GetAddOnMetadata = function() return "test" end

-- Widgets remember the last thing they were told.
local created = {}
local function widget()
	local w = { shown = true, level = 1, scripts = {} }
	setmetatable(w, { __index = function(_, k)
		if type(k) == "string" and k:match("^%u") then return noop end
	end })
	w.SetScript = function(s, k, f) s.scripts[k] = f end
	w.Show = function(s) s.shown = true end
	w.Hide = function(s) s.shown = false end
	w.SetShown = function(s, v) s.shown = v end
	w.SetText = function(s, t) s.text = t end
	w.SetAlpha = function(s, a) s.alpha = a end
	w.GetFrameLevel = function(s) return s.level end
	w.IsShown = function(s) return s.shown end
	w.IsMouseOver = function(s) return s.over or false end
	w.GetPoint = function() return "CENTER", nil, "CENTER", 5, 6 end
	w.CreateTexture, w.CreateFontString = widget, widget
	created[#created + 1] = w
	return w
end
CreateFrame = function() return widget() end

local plateFrames = {} -- the game reuses these: plate 1 can be a different mob each time
C_NamePlate = { GetNamePlateForUnit = function(u)
	if hide.plates then return nil end
	plateFrames[u] = plateFrames[u] or widget()
	return units[u] and plateFrames[u]
end }

local ns = {}
for _, f in ipairs({ "Core", "Track", "List", "Plates", "Commands" }) do
	assert(loadfile("MobMentality/" .. f .. ".lua"))("MobMentality", ns)
end
local M = ns.M
local function fire(event, ...) M.driver.scripts.OnEvent(M.driver, event, ...) end
local function step(dt)
	now = now + (dt or 0.2)
	M.driver.scripts.OnUpdate(M.driver, dt or 0.2)
end
local function plate(i, mob)
	units["nameplate" .. i] = mob
	fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i)
	return mob
end
local function unplate(i)
	fire("NAME_PLATE_UNIT_REMOVED", "nameplate" .. i)
	units["nameplate" .. i] = nil
end
local serial = 0
local function mob(name, threat, yards)
	serial = serial + 1
	return { name = name, guid = "Creature-" .. serial, hostile = true, combat = true, threat = threat, yards = yards }
end
local function list()
	local out = {}
	for i, e in ipairs((M:Sorted())) do
		out[i] = (issecretvalue(e.name) and "?" or e.name) .. ":" .. (e.dead and "dead" or e.lost and "lost" or e.state)
	end
	return table.concat(out, " ")
end
local function expect(want)
	local got = list()
	if got ~= want then error(("expected [%s], got [%s]"):format(want, got), 2) end
end
local function reset(group)
	units = { player = { name = "Me", role = "TANK" } }
	for k, v in pairs(group or {}) do units[k] = v end
	hide, inCombat = {}, true
	chat = {}
	fire("PLAYER_ENTERING_WORLD")
	M.db.sort, M.char.role, M.char.range = true, "auto", false
end
local PARTY = { party1 = { name = "Priest", role = "HEALER" }, party2 = { name = "OffTank", role = "TANK" }, partypet1 = { name = "Imp" } }

fire("ADDON_LOADED", "MobMentality")

-- Joining, who it's on, sorting
reset(PARTY)
plate(1, mob("Safe", { player = 3 }, 3))
plate(2, mob("Slip", { player = 2, party1 = 1 }, 3))
plate(3, mob("Loose", { player = 0, party1 = 3 }, 20))
plate(4, mob("Off", { party2 = 3 }, 50))
plate(5, mob("Pet", { partypet1 = 3 }, 50))
plate(6, mob("Strangers", nil, 3))
local idle = plate(7, mob("Idle", nil, 3)); idle.combat = false
plate(8, { name = "Friend", guid = "Player-1", combat = true })
step()
expect("Loose:loose Pet:loose Slip:slip Safe:safe Off:held")
M.db.sort = false
expect("Safe:safe Slip:slip Loose:loose Off:held Pet:loose")
M.db.sort = true
assert(M.frame.shown and M.frame.title.text:find("2 loose"))
local by = {}
for _, e in ipairs(M.rows) do by[e.name] = e end
assert(by.Safe.reach == "near" and by.Loose.reach == "mid" and by.Off.reach == "far")
assert(by.Loose.holder.name == "Priest" and by.Pet.holder.name == "Imp")
print("Rows, holders, sorting and range passed")

-- One spell decides range
M:Command("range zap")
assert(M.char.range == "Zap")
step()
assert(by.Loose.reach == "near" and by.Off.reach == "far")
M:Command("range nonsense")
assert(M.char.range == "Zap")
M:Command("range auto")
assert(M.char.range == false)
print("Range setting passed")

-- Taunted back, killed, reset, out of sight and back again
reset(PARTY)
local a = plate(1, mob("A", { party1 = 3 }, 3))
local b = plate(2, mob("B", { player = 3 }, 3))
local c = plate(3, mob("C", { player = 3 }, 3))
step() expect("A:loose B:safe C:safe")
a.threat = { player = 3, party1 = 1 }
step() expect("A:safe B:safe C:safe")
b.dead = true
step() expect("A:safe C:safe B:dead")
step(2) expect("A:safe C:safe")
a.combat = false
step() expect("C:safe")
unplate(3)
step() expect("C:lost")
local before = M.rows[1]
plate(9, c)
step() expect("C:safe")
assert(M.rows[1] == before, "the same mob keeps its row")
unplate(9) step() expect("C:lost") step(11) expect("")
assert(not M.frame.shown)
print("Taunt, death, reset and last seen passed")

-- A death seen only as the nameplate goes, or by the death event
reset(PARTY)
a = plate(1, mob("A", { player = 3 }, 3))
b = plate(2, mob("B", { player = 3 }, 3))
step()
a.dead = true
unplate(1)
fire("UNIT_DIED", b.guid); fire("UNIT_DIED", secret())
units.nameplate2 = nil
step() expect("A:dead B:dead")
print("Deaths passed")

-- Briefly on nobody's threat table: keep the row, then let it go
reset(PARTY)
a = plate(1, mob("A", { player = 3 }, 3))
step()
a.threat = nil
step() expect("A:unknown")
step(3) expect("")
print("Quiet mobs passed")

-- A target, boss or party target only gets its own row when it has no nameplate row
reset(PARTY)
a = plate(1, mob("A", { player = 3 }, 3))
b = mob("Far", { player = 3 }, 60)
units.target, units.boss1, units.party1target, units.party2target = a, a, b, b
step() expect("A:safe Far:safe")
assert(M.rows[1].isTarget and not M.rows[2].isTarget)
unplate(1) -- still your target
step() expect("A:safe Far:safe")
plate(4, a)
step() expect("A:safe Far:safe")
print("Targets and bosses aren't doubled: passed")

-- The end of a fight clears what's left
unplate(4); units.target, units.boss1, units.party1target, units.party2target = nil, nil, nil, nil
step() expect("A:lost Far:lost")
inCombat = false
step() expect("")
print("End of combat passed")

-- Not the tank
reset({ party1 = { name = "Priest", role = "HEALER" }, party2 = { name = "OffTank", role = "TANK" } })
units.player.role = "DAMAGER"
plate(1, mob("Mine", { player = 3, party2 = 0 }, 3))
plate(2, mob("Tanked", { player = 0, party2 = 3 }, 3))
plate(3, mob("Pulling", { player = 1, party2 = 2 }, 3))
plate(4, mob("OnHealer", { player = 0, party1 = 3 }, 3))
step() expect("Mine:onyou OnHealer:loose Pulling:careful Tanked:held")
M:Command("role tank")
step() expect("OnHealer:loose Mine:safe Tanked:held Pulling:held")
print("Damage and healer view passed")

-- Alone, nothing is loose or on fire
reset({ pet = { name = "Cat" } })
units.player.role = nil
plate(1, mob("A", { player = 3 }, 3))
plate(2, mob("B", { player = 0, pet = 3 }, 3))
step() expect("A:held B:held")
print("Solo passed")

-- Everything the game can hide is hidden: rows are still drawn, never doubled, and nothing errors
reset(PARTY)
hide = { name = true, guid = true, place = "party" }
fire("PLAYER_ENTERING_WORLD")
hide = { name = true, guid = true, place = "party" }
a = plate(1, mob("A", { party1 = 3 }, 3))
b = plate(2, mob("B", { player = 3 }, 3))
units.target, units.boss1, units.party1target = a, b, a
units.nameplate1target = units.party1
step() expect("?:loose ?:safe")
unplate(1)
step() expect("?:loose ?:safe")
plate(5, a)
step() expect("?:loose ?:safe")
hide.threat = true
step() expect("?:unknown ?:unknown")
unplate(2) units.boss1 = nil
step() expect("?:unknown ?:lost")
step(5) expect("?:unknown")
chat = {}
M:Command("report")
local said = table.concat(chat, "\n")
assert(said:find("party") and said:find("guid: hidden") and said:find("threat: "))
print("Hidden values passed")

-- Righteous Fury is remembered, even when the game says "no buff" because it's hiding them
reset(PARTY)
units.player.role = nil
local furyUp, withheld = true, false
C_UnitAuras = { GetPlayerAuraBySpellID = function() return furyUp and not withheld and {} or nil end }
C_Secrets = { ShouldAurasBeSecret = function() return withheld end }
inCombat = false
assert(not M:AmTank())
fire("UNIT_AURA", "player") assert(M:AmTank())
withheld = true
fire("UNIT_AURA", "player") assert(M:AmTank())
inCombat = true
fire("UNIT_AURA", "player") assert(M:AmTank())
withheld, furyUp, inCombat = false, false, false
fire("UNIT_AURA", "player") assert(not M:AmTank())
PallyProof = { isPaladin = true, IsTank = function(self) return self.isPaladin end }
assert(M:AmTank() and select(2, M:AmTank()) == "PallyProof")
PallyProof, C_UnitAuras, C_Secrets = nil, nil, nil
print("Tank detection passed")

-- A spell that doesn't work on this mob doesn't make it look further away
reset(PARTY)
a = plate(1, mob("A", { player = 3 }, 3))
local inRange = C_Spell.IsSpellInRange
C_Spell.IsSpellInRange = function(s, u) if s == 1 then return nil end return inRange(s, u) end
step() assert(M.rows[1].reach == "near")
C_Spell.IsSpellInRange = inRange
a.yards = 20
step() assert(M.rows[1].reach == "mid")
print("Unusable spells passed")

-- More enemies than rows
reset(PARTY)
for i = 1, 15 do plate(i, mob("M" .. i, { player = 3 }, 3)) end
step()
assert(M.frame.more.text == "+3 more")
print("Overflow passed")

-- A raid: you're also raidN, and aren't asked twice
inRaid = true
reset({ raid2 = { name = "Priest", role = "HEALER" }, party1 = {} })
units.raid1 = units.player
fire("GROUP_ROSTER_UPDATE")
assert(#M.members == 2)
plate(1, mob("A", { player = 0, raid2 = 3 }, 3))
step() expect("A:loose")
inRaid = false
print("Raid passed")

-- Marks on nameplates: loose mobs, and whichever row the cursor is over
local function marked()
	local out = {}
	for unit, m in pairs(M.marks) do
		if m.shown then out[#out + 1] = unit .. (m.pulse and " red" or " white") .. m.text.text end
	end
	table.sort(out)
	return table.concat(out, ", ")
end
local function marks(want)
	local got = marked()
	if got ~= want then error(("expected marks [%s], got [%s]"):format(want, got), 2) end
end
local rowFrames = {}
for _, w in ipairs(created) do if w.stripe then rowFrames[#rowFrames + 1] = w end end
local function hover(i)
	M.frame.over = i ~= nil
	for j, r in ipairs(rowFrames) do r.over = i == j end
	step(0.04)
end
reset(PARTY)
hide = { name = true, guid = true } -- as in a dungeon
a = plate(1, mob("A", { party1 = 3 }, 3))
b = plate(2, mob("B", { player = 3 }, 3))
step() expect("?:loose ?:safe") marks("nameplate1 red> Priest")
hover(2) marks("nameplate1 red> Priest, nameplate2 white")
hover(1) marks("nameplate1 white> Priest")
hover(nil) marks("nameplate1 red> Priest")
a.threat = { player = 3 }
step() marks("")
b.threat = { party1 = 3 }
step() marks("nameplate2 red> Priest")
unplate(2) marks("") -- at once, before another mob gets this plate
plate(2, mob("C", { player = 3 }, 3))
step() marks("")
M.db.plates = true
units.nameplate2.threat = { party1 = 3 }
step() marks("nameplate2 red> Priest")
M:Command("plates") marks("")
M:Command("plates") marks("nameplate2 red> Priest")
M:Command("off") step() marks("")
M:Command("on") step() marks("nameplate2 red> Priest")
units.nameplate2.dead = true
step() marks("")
hide.plates = true -- the game won't hand over the plate
plate(6, mob("D", { party1 = 3 }, 3))
step() marks("")
hide.plates = nil
units.target = units.nameplate1
M:Command("move") step() marks("nameplate1 red> Priestbro")
M:Command("move") units.target = nil
fire("PLAYER_ENTERING_WORLD") marks("")
print("Nameplate marks passed")

-- Moving, and every other command
reset(PARTY)
M:Command("move") assert(M.moving and M.frame.shown)
step()
M.frame.scripts.OnDragStop(M.frame)
assert(M.db.point == "CENTER" and M.db.x == 5)
M:Command("move") assert(not M.moving and not M.frame.shown)
for _, cmd in ipairs({ "", "sort", "sort", "rows 5", "rows 99", "scale 1.5", "reset", "off", "on", "report clear", "report", "what" }) do M:Command(cmd) end
assert(M.db.rows == 5 and M.db.scale == 1 and M.db.enabled)
print("Commands passed")
