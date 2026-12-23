-- Consumeration: key binding names and /cons.

local _, ns = ...
local C = ns.C
local safe = C.safe

BINDING_HEADER_CONSUMERATION = "Consumeration"
_G["BINDING_NAME_" .. C.BINDING] = "Consume next (one per press)"
BINDING_NAME_CONSUMERATION_TOGGLE = "Open/close slots and settings"

local SHOW_TEXT = {
	always = "always",
	raid = "in a raid group or raid instance",
	group = "in any group, dungeon or raid",
	never = "never (your key still works)",
}

local HELP = {
	"|cff66d9a6/cons|r - slots and settings (or right-click the bar's status icon)",
	"|cff66d9a6/cons status|r - where every slot stands (or hover the status icon)",
	"|cff66d9a6/cons bind|r <key> - bind the consume-next key (now: %s); |cff66d9a6/cons unbind|r",
	"|cff66d9a6/cons elixirs|r <1-5> - how many elixir slots (now %d)",
	"|cff66d9a6/cons potions|r <1-5> - how many potion slots (now %d); click one to drink it",
	"|cff66d9a6/cons show|r always || raid || group || never - when the bar shows (now: %s)",
	"|cff66d9a6/cons warn|r <minutes> - refresh below this many minutes (now %d)",
	"|cff66d9a6/cons min|r <minutes> - shortest buff an item needs to be offered for elixir slots (now %d)",
	"|cff66d9a6/cons clear|r <slot> || all - clear a slot, or all of them (food, flask, elixir1-5, alcohol, weapon, offhand, potion, potion2-5)",
	"|cff66d9a6/cons lock|r || |cff66d9a6unlock|r || |cff66d9a6reset|r || |cff66d9a6scale|r <0.5-2> - the bar (lock: shift-drag doesn't move it)",
	"|cff66d9a6/cons order reset|r - put the slots back in their first order (shift-drag icons to change it)",
	"|cff66d9a6/cons chat|r || |cff66d9a6sound|r - chat reminders / ready check sound on or off",
	"|cff66d9a6/cons debug|r - what Consumeration can see (for bug reports)",
}

function C:BindKey(key)
	if InCombatLockdown() then
		self:Print("Key bindings can't be changed in combat.")
		return
	end
	key = (key or ""):upper():gsub("%s+", "")
	if key == "" then
		self:Print("Usage: /cons bind <key>, e.g. /cons bind F5 or /cons bind SHIFT-R")
		return
	end
	local old = safe(GetBindingAction, key)
	if not safe(SetBinding, key, self.BINDING) then
		self:Print("Couldn't bind %s. Try Key Bindings > AddOns > Consumeration instead.", key)
		return
	end
	local set = safe(GetCurrentBindingSet)
	if set then pcall(SaveBindings, set) end
	if old and old ~= "" and old ~= self.BINDING then
		self:Print("%s now consumes next (it was bound to %s before).", key, safe(GetBindingName, old) or old)
	else
		self:Print("%s now consumes next.", key)
	end
	self:MarkDirty()
end

function C:UnbindKeys()
	if InCombatLockdown() then
		self:Print("Key bindings can't be changed in combat.")
		return
	end
	local keys = { GetBindingKey(self.BINDING) }
	for _, key in ipairs(keys) do pcall(SetBinding, key) end
	local set = safe(GetCurrentBindingSet)
	if set then pcall(SaveBindings, set) end
	self:Print((#keys > 0) and ("Unbound " .. table.concat(keys, ", ") .. ".") or "No key was bound.")
	self:MarkDirty()
end

function C:Command(msg)
	if not self.db then return end
	local words = {}
	for w in (msg or ""):gmatch("%S+") do words[#words + 1] = w end
	local cmd = (words[1] or ""):lower()
	local rest = table.concat(words, " ", 2)
	local db = self.db

	if cmd == "" then
		self:ToggleWindow()
	elseif cmd == "help" or cmd == "?" then
		local values = { self:KeyText() or "none", self:ElixirCount(), self:PotionCount(), db.show, db.warn, db.minDuration }
		local vi = 0
		for _, line in ipairs(HELP) do
			local n = select(2, line:gsub("%%[sd]", ""))
			local args = {}
			for _ = 1, n do
				vi = vi + 1
				args[#args + 1] = values[vi]
			end
			self:Print(line, unpack(args))
		end
	elseif cmd == "status" or cmd == "list" then
		self:PrintStatus()
	elseif cmd == "bind" then
		self:BindKey(rest)
	elseif cmd == "unbind" then
		self:UnbindKeys()
	elseif cmd == "elixirs" then
		local n = tonumber(rest)
		if n and n >= 1 and n <= self.MAX_ELIXIRS then
			self.char.elixirs = math.floor(n)
			local n = self:ElixirCount()
			self:Print("%d elixir slot%s%s.", n, (n == 1) and "" or "s", InCombatLockdown() and " (the bar changes after combat)" or "")
		else
			self:Print("Usage: /cons elixirs <1-%d> (now %d)", self.MAX_ELIXIRS, self:ElixirCount())
		end
	elseif cmd == "potions" then
		local n = tonumber(rest)
		if n and n >= 1 and n <= self.MAX_POTIONS then
			self.char.potions = math.floor(n)
			local n = self:PotionCount()
			self:Print("%d potion slot%s%s. Click a potion's icon to drink it; your key never does.", n, (n == 1) and "" or "s",
				InCombatLockdown() and " (the bar changes after combat)" or "")
		else
			self:Print("Usage: /cons potions <1-%d> (now %d)", self.MAX_POTIONS, self:PotionCount())
		end
	elseif cmd == "show" then
		local mode = rest:lower()
		if mode == "hidden" or mode == "hide" then mode = "never" end
		if SHOW_TEXT[mode] then
			db.show = mode
			self:Print("The bar shows %s.", SHOW_TEXT[mode])
		else
			self:Print("Usage: /cons show always, raid, group or never (now: %s)", db.show)
		end
	elseif cmd == "warn" then
		local n = tonumber(rest)
		if n and n >= 0 and n <= 120 then
			db.warn = n
			self:Print("Refresh below %d minutes.", n)
		else
			self:Print("Usage: /cons warn <0-120> (minutes, now %d)", db.warn)
		end
	elseif cmd == "min" then
		local n = tonumber(rest)
		if n and n >= 1 and n <= 240 then
			db.minDuration = n
			self:Print("Items whose buff lasts less than %d minutes aren't offered for elixir slots.", n)
		else
			self:Print("Usage: /cons min <1-240> (minutes, now %d)", db.minDuration)
		end
	elseif cmd == "clear" or cmd == "empty" or cmd == "forget" then
		local which = rest:lower():gsub("%s+", "")
		if which == "all" then
			self:ClearAll()
		elseif self.SLOT_BY_KEY[which] then
			self:Assign(which, nil)
			self:Print("%s cleared.", self.SLOT_BY_KEY[which].label)
		else
			self:Print("Usage: /cons clear food, flask, elixir1-5, alcohol, weapon, offhand, potion, potion2-5 or all")
		end
	elseif cmd == "lock" then
		db.locked = true
		self:Print("Bar locked: shift-drag doesn't move it now (/cons unlock).")
	elseif cmd == "unlock" then
		db.locked = false
		self:Print("Bar unlocked: shift-drag its status icon (or its edge) to move it.")
	elseif cmd == "scale" then
		local n = tonumber(rest)
		if n and n >= 0.5 and n <= 2 then
			db.scale = n
			self:PlaceHUD()
			if InCombatLockdown() then self:Print("The bar changes after combat.") end
		else
			self:Print("Usage: /cons scale <0.5-2> (now %s)", tostring(db.scale))
		end
	elseif cmd == "order" then
		if rest:lower():gsub("%s+", "") == "reset" then
			if InCombatLockdown() then
				self:Print("Can't rearrange the bar in combat.")
			else
				self:ResetOrder()
				self:Print("Slots back in their first order.")
			end
		else
			local names = {}
			for _, d in ipairs(self:ActiveDefs()) do names[#names + 1] = self:SlotItemName(d.key) end
			self:Print("Order (first to last): %s. Shift-drag an icon onto another to change it; /cons order reset to undo.", table.concat(names, ", "))
		end
	elseif cmd == "reset" then
		db.point, db.relPoint, db.x, db.y, db.scale = "CENTER", "CENTER", 0, -260, 1
		self:PlaceHUD()
		self:Print("Bar moved back%s.", InCombatLockdown() and " after combat" or "")
	elseif cmd == "chat" then
		db.chat = not db.chat
		self:Print("Chat reminders %s.", db.chat and "on" or "off")
	elseif cmd == "sound" then
		db.sound = not db.sound
		self:Print("Ready check sound %s.", db.sound and "on" or "off")
	elseif cmd == "stacking" or cmd == "stack" or cmd == "knocks" then
		self:Print("Consumeration can't know ahead of time which buffs knock each other off, and never reorders anything. " ..
			"When one of your slots' items knocks another's buff off, it tells you then, on screen and in chat. Your key uses " ..
			"things left to right: shift-drag the one that has to go on first further left.")
	elseif cmd == "debug" then
		self:Debug()
	else
		self:Print("Unknown command '%s'. /cons help for the list.", cmd)
	end
	self:MarkDirty()
end

SLASH_CONSUMERATION1 = "/cons"
SLASH_CONSUMERATION2 = "/consumeration"
SlashCmdList.CONSUMERATION = function(msg) C:Command(msg) end
