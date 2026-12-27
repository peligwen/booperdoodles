-- Bar None: pointing your keys at the spells.
--
-- Each hotkey presses an invisible secure button that runs its macro. These are override bindings:
-- they sit on top of your normal key bindings and never change them, so whatever a key did before
-- comes back when you remove its spell. None of this can change in combat, so changes wait.

local _, ns = ...
local B = ns.B
local safe = B.safe

local buttons = {}
B.buttons = buttons

-- While you're controlling something else (Mind Control, a vehicle) the keys go back to normal, so
-- its own bar works. That can start mid-fight, so the game's secure code does it.
local BAR_STATE = "[possessbar][overridebar][vehicleui] off; on"
local ON_STATE = [[
	self:ClearBindings()
	if newstate == "on" then
		for i = 1, self:GetAttribute("keys") or 0 do
			self:SetBindingClick(true, self:GetAttribute("key" .. i), self:GetAttribute("button" .. i))
		end
	end
]]

local owner
local function Owner()
	if owner then return owner end
	local ok, f = pcall(CreateFrame, "Frame", "BarNoneBinder", UIParent, "SecureHandlerStateTemplate")
	owner = ok and f or CreateFrame("Frame", "BarNoneBinderPlain", UIParent)
	if ok and type(RegisterStateDriver) == "function" then
		owner:SetAttribute("_onstate-bar", ON_STATE)
		RegisterStateDriver(owner, "bar", BAR_STATE)
	end
	return owner
end

local function Button(i)
	local b = buttons[i]
	if b then return b end
	b = CreateFrame("Button", "BarNoneButton" .. i, UIParent, "SecureActionButtonTemplate")
	b:SetSize(1, 1)
	b:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
	-- Down or up: the button follows your "press on key down" setting, like the action bar
	b:RegisterForClicks("AnyDown", "AnyUp")
	b:SetAttribute("type", "macro")
	buttons[i] = b
	return b
end

-- Make the game match your list. Returns false when that has to wait for the end of combat.
function B:Apply()
	if InCombatLockdown() then
		self.waiting = true
		return false
	end
	self.waiting = false
	local f = Owner()
	ClearOverrideBindings(f)
	local binds = self.char.enabled and self.char.binds or {}
	f:SetAttribute("keys", #binds)
	local on = f:GetAttribute("state-bar") ~= "off"
	for i, bind in ipairs(binds) do
		local b = Button(i)
		b:SetAttribute("macrotext", self:Macro(bind))
		local name = "BarNoneButton" .. i
		f:SetAttribute("key" .. i, bind.key)
		f:SetAttribute("button" .. i, name)
		if on then SetOverrideBindingClick(f, true, bind.key, name) end
	end
	return true
end

B:On("PLAYER_REGEN_ENABLED", function(self)
	if self.waiting and self.char then self:Apply() end
end)

-- Apply, and say so if it has to wait.
function B:Changed()
	if not self:Apply() then self:Print("That takes effect after combat.") end
	if self.RefreshWindow then self:RefreshWindow() end
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
local NEVER = { ESCAPE = true, BUTTON1 = true, BUTTON2 = true, ENTER = true }
local MODIFIERS = { "ALT", "CTRL", "SHIFT", "META" } -- the order the game writes them in

-- "shift-e" -> "SHIFT-E", or nil and why not.
function B.ParseKey(text)
	text = text:upper()
	local have, found = {}, true
	while found do
		found = false
		for _, m in ipairs(MODIFIERS) do
			if text:sub(1, #m + 1) == m .. "-" and #text > #m + 1 then
				have[m], found = true, true
				text = text:sub(#m + 2)
			end
		end
	end
	if text == "" or text:find("%s") then return nil, "That isn't a key." end
	if NEVER[text] then return nil, text .. " has to stay as it is." end
	local out = ""
	for _, m in ipairs(MODIFIERS) do
		if have[m] then out = out .. m .. "-" end
	end
	return out .. text
end

function B.KeyText(key)
	local text = safe(_G.GetBindingText, key)
	return type(text) == "string" and text ~= "" and text or key
end

-- What a key does in the game's own key bindings, or nil.
function B.NormalUse(key)
	local action = safe(_G.GetBindingAction, key)
	if type(action) ~= "string" or action == "" then return nil end
	local name = safe(_G.GetBindingName, action)
	return type(name) == "string" and name ~= "" and name or action
end

function B:Find(key)
	for i, bind in ipairs(self.char.binds) do
		if bind.key == key then return i, bind end
	end
end

-- Put a spell (an ID or a name) on a key. Returns what happened, for you to read.
function B:Set(key, spell)
	local parsed, why = B.ParseKey(key)
	if not parsed then return false, why end
	local bind
	bind, why = self:Describe(spell)
	if not bind then return false, why end
	bind.key = parsed
	local i, old = self:Find(parsed)
	if i then
		if old.spell == bind.spell then bind.order = old.order end
		self.char.binds[i] = bind
	else
		table.insert(self.char.binds, bind)
	end
	self:Changed()
	local text = string.format("%s: %s%s", B.KeyText(parsed), bind.spell, bind.rank and (" (" .. bind.rank .. ")") or "")
	if old and old.spell ~= bind.spell then
		text = text .. " (was " .. old.spell .. ")"
	elseif not old then
		local use = B.NormalUse(parsed)
		if use then text = text .. " (instead of " .. use .. ", which comes back if you remove this)" end
	end
	return true, text
end

function B:Remove(key)
	local i, bind = self:Find(key)
	if not i then return nil end
	table.remove(self.char.binds, i)
	self:Changed()
	return bind
end

-- Take a spell off every key it's on. Returns how many.
function B:RemoveSpell(spell)
	local name, n = B.SpellInfo(spell), 0
	for i = #self.char.binds, 1, -1 do
		if self.char.binds[i].spell == name then
			table.remove(self.char.binds, i)
			n = n + 1
		end
	end
	if n > 0 then self:Changed() end
	return n
end
