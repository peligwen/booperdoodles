-- Offline regression tests. From the root of the repository run: lua BarNone/tests/regression.lua
-- Simulates client events and APIs without connecting to the game.
if type(GetBuildInfo) == "function" then error("Offline tests only") end
local function noop() end
local combat, mods, tooltipSpell = false, {}, nil

local SECRET = {}
local function secret() return setmetatable({}, SECRET) end
function issecretvalue(v) return type(v) == "table" and getmetatable(v) == SECRET end

InCombatLockdown = function() return combat end
IsAltKeyDown = function() return mods.alt end
IsControlKeyDown = function() return mods.ctrl end
IsShiftKeyDown = function() return mods.shift end
GetAddOnMetadata = function() return "test" end
SlashCmdList, UIParent = {}, {}
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) chat[#chat + 1] = s end }

local spells = {
	[2061] = { name = "Flash Heal", helpful = true, rank = "Rank 1" }, [9472] = { name = "Flash Heal", helpful = true, rank = "Rank 2", best = true },
	[21562] = { name = "Fortitude", helpful = true, best = true }, [585] = { name = "Smite", harmful = true, best = true },
	[527] = { name = "Dispel Magic", helpful = true, harmful = true, best = true }, [2006] = { name = "Resurrection", helpful = true, best = true },
	[355] = { name = "Taunt", harmful = true, best = true }, [10] = { name = "Blizzard", harmful = true, best = true },
	[586] = { name = "Fade", best = true }, [7001] = { name = "New Mend", helpful = true, harmful = true, best = true },
	[14522] = { name = "Toughness", passive = true, best = true }, [100] = { name = "Unlearned" },
}
local function find(s)
	if type(s) == "number" then return s, spells[s] end
	for id, i in pairs(spells) do if i.best and i.name:lower() == s:lower() then return id, i end end
end
C_Spell = {
	GetSpellInfo = function(s) local id, i = find(s) return i and { name = i.name, spellID = id, iconID = 1 } end,
	IsSpellHelpful = function(s) return select(2, find(s)).helpful == true end,
	IsSpellHarmful = function(s) return select(2, find(s)).harmful == true end,
	IsSpellPassive = function(s) return select(2, find(s)).passive == true end,
	GetSpellSubtext = function(s) return select(2, find(s)).rank or "" end,
}
TooltipUtil = { GetDisplayedSpell = function() if tooltipSpell then return "x", tooltipSpell end end }
GetBindingAction = function(key) return key == "W" and "MOVEFORWARD" or "" end
GetBindingName = function() return "Move Forward" end

-- Widgets; secure ones refuse changes in combat, as the game does
local named = {}
local function widget(_, name)
	local w = { shown = true, attrs = {}, scripts = {} }
	setmetatable(w, { __index = function(_, k) if type(k) == "string" and k:match("^%u") then return noop end end })
	w.SetScript = function(s, k, f) s.scripts[k] = f end
	w.Show = function(s) s.shown = true end
	w.Hide = function(s) s.shown = false end
	w.SetShown = function(s, v) s.shown = v end
	w.IsShown = function(s) return s.shown end
	w.SetText = function(s, t) s.text = t end
	w.EnableKeyboard = function(s, v) s.keyboard = v end
	w.SetPropagateKeyboardInput = function(s, v) assert(not combat, "protected in combat") s.propagate = v end
	w.SetAttribute = function(s, k, v) assert(not combat, "protected in combat") s.attrs[k] = v end
	w.GetAttribute = function(s, k) return s.attrs[k] end
	w.CreateTexture, w.CreateFontString = function() return widget() end, function() return widget() end
	if name then named[name] = w end
	return w
end
CreateFrame = widget
GameTooltip = widget()

local bound = {}
ClearOverrideBindings = function() assert(not combat, "protected in combat") bound = {} end
SetOverrideBindingClick = function(_, priority, key, name)
	assert(not combat, "protected in combat")
	assert(priority and named[name])
	bound[key] = name
end
local driver
RegisterStateDriver = function(f, state, conditions) driver = { f = f, state = state, conditions = conditions } end
-- The game's secure code may act in combat
local function secureState(value)
	local f = driver.f
	f.attrs["state-" .. driver.state] = value
	local handle = { GetAttribute = function(_, k) return f.attrs[k] end, ClearBindings = function() bound = {} end,
		SetBindingClick = function(_, _, key, name) bound[key] = name end }
	local run = assert(loadstring("local self, newstate = ... " .. f.attrs["_onstate-" .. driver.state]))
	run(handle, value)
end

local ns = {}
for _, f in ipairs({ "Core", "Spells", "Keys", "Bind", "Window", "Commands" }) do
	assert(loadfile("BarNone/" .. f .. ".lua"))("BarNone", ns)
end
local B = ns.B
local function fire(event, ...) B.eventFrame.scripts.OnEvent(B.eventFrame, event, ...) end

---------------------------------------------------------------------------
-- Who a key would cast on: a small reading of the game's macro rules
---------------------------------------------------------------------------
local function castOn(key, world)
	local text = named[bound[key]].attrs.macrotext
	assert(#text <= 255)
	local groups, spell = text:match("^/cast ([%[%]@,%a]-) ?([^%[%]]+)$")
	assert(spell, text)
	if groups == "" then return "default", spell end
	for g in groups:gmatch("%[(.-)%]") do
		local unit, ok = nil, true
		for word in g:gmatch("[^,]+") do
			if word:sub(1, 1) == "@" then unit = word:sub(2) end
		end
		local u = world[unit or "target"]
		for word in g:gmatch("[^,]+") do
			if word == "help" then ok = ok and u and u.friend
			elseif word == "harm" then ok = ok and u and not u.friend
			elseif word == "dead" then ok = ok and u and u.dead
			elseif word == "nodead" then ok = ok and not (u and u.dead) end
		end
		if ok then return unit or "target", spell end
	end
	return "nobody", spell
end
local function expect(key, world, want)
	local got = castOn(key, world)
	if got ~= want then error(("%s: expected %s, got %s"):format(key, want, got), 2) end
end
local friend, foe, corpse = { friend = true }, {}, { friend = true, dead = true }

-- Heals: mouseover, then target, then you
fire("ADDON_LOADED", "BarNone")
assert(B:Set("e", "flash heal"))
assert(bound.E and B.char.binds[1].kind == "heal")
expect("E", { mouseover = friend, target = friend }, "mouseover")
expect("E", { mouseover = foe, target = friend }, "target")
expect("E", { mouseover = corpse, target = friend }, "target")
expect("E", { target = foe }, "player")
expect("E", { target = corpse }, "player")
expect("E", {}, "player")
print("Heals passed")

-- The other kinds
for key, spell in pairs({ F1 = "Fortitude", F2 = "Smite", F3 = "Dispel Magic", F4 = "Resurrection", F5 = "Taunt", F6 = "Blizzard", F7 = "Fade", F8 = "New Mend" }) do
	assert(B:Set(key, spell))
end
expect("F1", {}, "player")
expect("F2", { mouseover = foe, target = foe }, "target")
expect("F3", { mouseover = foe, target = friend }, "mouseover")
expect("F3", { mouseover = friend }, "mouseover")
expect("F3", {}, "target")
expect("F4", { mouseover = corpse, target = friend }, "mouseover")
expect("F4", { mouseover = friend, target = corpse }, "target")
expect("F5", { mouseover = foe, target = friend }, "mouseover")
expect("F5", { mouseover = friend, target = foe }, "target")
expect("F6", {}, "cursor")
expect("F7", {}, "default")
expect("F8", { mouseover = friend }, "mouseover")
print("Every kind of spell passed")

-- Changing a kind changes all of its keys; one key can differ
B:Command("order heals target self")
expect("E", { mouseover = friend, target = friend }, "target")
expect("F1", { mouseover = friend, target = friend }, "mouseover")
B:Command("order heal focus mouseover me")
assert(B:KindOrder("heal") == "focus mouseover self")
expect("E", { focus = friend, mouseover = friend }, "focus")
B:Command("order attack self") assert(B:KindOrder("attack") == "target")
B:Command("order nonsense") B:Command("order")
B:Command("order heal default") assert(B.db.orders.heal == nil)
B.char.binds[1].order = "self"
B:Changed()
expect("E", { mouseover = friend }, "player")
assert(B:Set("E", "Flash Heal") and B.char.binds[1].order == "self") -- same spell again: kept
B.char.binds[1].order = nil
B:Changed()
print("Changing who spells go to passed")

-- Lower ranks, passives and spells you don't have
assert(B:Set("F9", 2061))
assert(named[bound.F9].attrs.macrotext:find("Flash Heal(Rank 1)", 1, true))
assert(not named[bound.E].attrs.macrotext:find("Rank"))
assert(not B:Set("F10", 14522) and not B:Set("F10", 100) and not B:Set("F10", "Nothing") and not bound.F10)
print("Ranks and refusals passed")

-- Key names, and what a key did before
assert(B.ParseKey("shift-alt-e") == "ALT-SHIFT-E" and B.ParseKey("ctrl--") == "CTRL--" and B.ParseKey("-") == "-")
assert(not B.ParseKey("escape") and not B.ParseKey("button1") and not B.ParseKey(""))
local _, said = B:Set("w", "Smite")
assert(said:find("Move Forward"))
_, said = B:Set("w", "Taunt")
assert(said:find("was Smite") and not said:find("Move Forward"))
B:Command("clear w") assert(not bound.W and not B:Find("W"))
print("Key names passed")

-- Combat: nothing protected is touched, and changes arrive afterwards
combat = true
B:Command("set f11 Smite") B:Command("clear f2")
assert(not bound.F11 and bound.F2)
B:StartBinding() assert(not B.binding)
combat = false
fire("PLAYER_REGEN_ENABLED")
assert(bound.F11 and not bound.F2)
print("Combat passed")

-- Controlling something else hands the keys back, mid-fight too
combat = true
local before = bound.E
secureState("off") assert(next(bound) == nil)
secureState("on") assert(bound.E == before and bound.F11 and not bound.F2)
combat = false
secureState("off")
B:Changed() assert(next(bound) == nil)
secureState("on") assert(bound.E)
B:Command("off") assert(next(bound) == nil)
secureState("off") secureState("on") assert(next(bound) == nil)
B:Command("on") assert(bound.E)
print("Mind Control and on/off passed")

-- Hover over a spell and press a key
local function press(key)
	local banner = B.banner
	banner.scripts.OnKeyDown(banner, key)
	return not banner.propagate -- true when we kept it from the game
end
B:Command("bind") assert(B.binding and B.banner.shown)
assert(not press("P")) -- no spell under the cursor: the game gets it
tooltipSpell = 585
assert(not press("LSHIFT"))
mods.shift = true
assert(press("Q") and bound["SHIFT-Q"])
mods.shift = nil
fire("GLOBAL_MOUSE_DOWN", "Button4") assert(bound.BUTTON4)
fire("GLOBAL_MOUSE_DOWN", "LeftButton") assert(not bound.BUTTON1)
assert(press("DELETE") and not bound["SHIFT-Q"] and not bound.BUTTON4 and not bound.F11)
tooltipSpell = secret()
assert(not press("Z"))
tooltipSpell = nil
assert(press("ESCAPE") and not B.binding and not B.banner.shown)
fire("GLOBAL_MOUSE_DOWN", "Button4") assert(not bound.BUTTON4)
B:StartBinding() fire("PLAYER_REGEN_DISABLED") assert(not B.binding)
print("Hover and press passed")

-- The window
B:Command("")
local win = named.BarNoneWindow
assert(win.shown and win.keys[1].spell.text == "Flash Heal")
win.keys[1].order.scripts.OnClick(nil, "LeftButton")
assert(B.char.binds[1].order == "mouseover target self")
win.keys[1].order.scripts.OnClick(nil, "RightButton")
assert(B.char.binds[1].order == nil)
win.kinds[1].order.scripts.OnClick(nil, "LeftButton")
assert(B:KindOrder("heal") == "mouseover target")
win.kinds[1].order.scripts.OnClick(nil, "RightButton")
assert(B.db.orders.heal == nil)
local count = #B.char.binds
win.keys[1].remove.scripts.OnClick()
assert(#B.char.binds == count - 1 and not bound.E)
for i = 1, 20 do B:Set("NUMPAD" .. i, "Smite") end
win.scripts.OnMouseWheel(nil, -100)
assert(win.keys[14].bind == B.char.binds[#B.char.binds])
win.scripts.OnKeyDown(win, "A") assert(win.propagate and win.shown)
win.scripts.OnKeyDown(win, "ESCAPE") assert(not win.shown and not win.keyboard)
combat = true
B:Command("") assert(win.shown and not win.keyboard) -- opened in combat, it can't swallow your keys
combat = false
fire("PLAYER_REGEN_ENABLED") assert(win.keyboard and win.propagate)
B:Command("")
print("Window passed")

-- Next login: keys come back before the spellbook is ready, and broken entries are dropped
BarNoneCharDB.binds = { { key = "E", spell = "Flash Heal", id = 9472, kind = "heal" }, { key = "R" }, "junk", { key = "T", spell = "X", kind = "gone" } }
local info = C_Spell.GetSpellInfo
C_Spell.GetSpellInfo = noop
fire("ADDON_LOADED", "BarNone")
assert(#B.char.binds == 1)
expect("E", {}, "player")
C_Spell.GetSpellInfo = info
for _, c in ipairs({ "help", "list", "set", "set e", "what" }) do B:Command(c) end
print("Login passed")
