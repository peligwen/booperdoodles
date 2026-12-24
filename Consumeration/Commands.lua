-- Consumeration: key binding name and /cons.

local _, ns = ...
local C = ns.C
local Paint = C.Paint

BINDING_HEADER_CONSUMERATION = "Consumeration"
BINDING_NAME_CONSUMERATION_TOGGLE = "Open/close slots and settings"

local SHOW_TEXT = { always = "always", raid = "in raids", group = "in groups", never = "hidden (just the icon)" }

-- { command, what it does, the setting's value now (or nil) }
local HELP = {
	{ "", "slots and settings" },
	{ "status", "where every slot stands" },
	{ "elixirs <1-5>", "elixir slots", function() return C:ElixirCount() end },
	{ "potions <1-5>", "potion slots", function() return C:PotionCount() end },
	{ "show always||raid||group||never", "when the bar shows", function() return C.db.show end },
	{ "warn <minutes>", "a click refreshes a buff below this", function() return C.db.warn end },
	{ "min <minutes>", "shortest buff offered for elixir slots", function() return C.db.minDuration end },
	{ "clear <slot>||all", "clear a slot, or all" },
	{ "lock||unlock||reset||scale <0.5-2>", "the bar's place and size" },
	{ "order||order reset", "list or reset the slot order" },
	{ "chat||sound", "chat reminders, ready check sound" },
	{ "debug", "for bug reports" },
}

local function OnOff(v) return v and Paint("green", "on") or Paint("red", "off") end
local function Value(v) return Paint("yellow", tostring(v)) end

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
		for _, h in ipairs(HELP) do
			self:Print("%s - %s%s", "|cff66d9a6" .. strtrim("/cons " .. h[1]) .. "|r", h[2],
				h[3] and (" (" .. Value(h[3]()) .. ")") or "")
		end
	elseif cmd == "status" or cmd == "list" then
		self:PrintStatus()
	elseif cmd == "elixirs" then
		local n = tonumber(rest)
		if n and n >= 1 and n <= self.MAX_ELIXIRS then
			self.char.elixirs = math.floor(n)
			self:Print("Elixir slots: %s", Value(self:ElixirCount()))
		else
			self:Print("/cons elixirs <1-%d>", self.MAX_ELIXIRS)
		end
	elseif cmd == "potions" then
		local n = tonumber(rest)
		if n and n >= 1 and n <= self.MAX_POTIONS then
			self.char.potions = math.floor(n)
			self:Print("Potion slots: %s", Value(self:PotionCount()))
		else
			self:Print("/cons potions <1-%d>", self.MAX_POTIONS)
		end
	elseif cmd == "show" then
		local mode = rest:lower()
		if mode == "hidden" or mode == "hide" then mode = "never" end
		if SHOW_TEXT[mode] then
			db.show = mode
			self:Print("Bar: %s", Value(SHOW_TEXT[mode]))
		else
			self:Print("/cons show always, raid, group or never")
		end
	elseif cmd == "warn" then
		local n = tonumber(rest)
		if n and n >= 0 and n <= 120 then
			db.warn = n
			self:Print("Refresh below: %s", Value(n .. " min"))
		else
			self:Print("/cons warn <0-120>")
		end
	elseif cmd == "min" then
		local n = tonumber(rest)
		if n and n >= 1 and n <= 240 then
			db.minDuration = n
			self:Print("Shortest elixir buff: %s", Value(n .. " min"))
		else
			self:Print("/cons min <1-240>")
		end
	elseif cmd == "clear" or cmd == "empty" or cmd == "forget" then
		local which = rest:lower():gsub("%s+", "")
		if which == "all" then
			self:ClearAll()
			self:Print("All slots cleared.")
		elseif self.SLOT_BY_KEY[which] then
			self:Assign(which, nil)
			self:Print("%s cleared.", self.SLOT_BY_KEY[which].label)
		else
			self:Print("/cons clear food, flask, elixir1-5, alcohol, weapon, offhand, potion, potion2-5 or all")
		end
	elseif cmd == "lock" then
		db.locked = true
		self:Print("Bar: %s", Value("locked"))
	elseif cmd == "unlock" then
		db.locked = false
		self:Print("Bar: %s", Value("unlocked (shift-drag to move)"))
	elseif cmd == "scale" then
		local n = tonumber(rest)
		if n and n >= 0.5 and n <= 2 then
			db.scale = n
			self:PlaceHUD()
			self:Print("Bar scale: %s", Value(n))
		else
			self:Print("/cons scale <0.5-2>")
		end
	elseif cmd == "order" then
		if rest:lower():gsub("%s+", "") == "reset" then
			if InCombatLockdown() then
				self:Notice("Can't rearrange the bar in combat.")
			else
				self:ResetOrder()
				self:Print("Slot order reset.")
			end
		else
			local names = {}
			for _, d in ipairs(self:ActiveDefs()) do names[#names + 1] = self:SlotItemName(d.key) end
			self:Print("Order: %s", table.concat(names, ", "))
		end
	elseif cmd == "reset" then
		db.point, db.relPoint, db.x, db.y, db.scale = "CENTER", "CENTER", 0, -260, 1
		self:PlaceHUD()
		self:Print("Bar position reset.")
	elseif cmd == "chat" then
		db.chat = not db.chat
		self:Print("Chat reminders: %s", OnOff(db.chat))
	elseif cmd == "sound" then
		db.sound = not db.sound
		self:Print("Ready check sound: %s", OnOff(db.sound))
	elseif cmd == "debug" then
		self:Debug()
	else
		self:Print("Unknown command. Try /cons help")
	end
	if InCombatLockdown() and (cmd == "elixirs" or cmd == "potions" or cmd == "show" or cmd == "scale" or cmd == "reset") then
		self:Notice("The bar changes after combat.", 1, 0.82, 0)
	end
	self:MarkDirty()
end

SLASH_CONSUMERATION1 = "/cons"
SLASH_CONSUMERATION2 = "/consumeration"
SlashCmdList.CONSUMERATION = function(msg) C:Command(msg) end
