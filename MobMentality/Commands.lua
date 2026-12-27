-- Mob Mentality: /mobs

local _, ns = ...
local M = ns.M

local function Value(v) return "|cffffffff" .. tostring(v) .. "|r" end

local HELP = {
	"/mobs move - show sample rows and drag the list, with a sample mark on your target; again when you're done",
	"/mobs plates - marks on loose mobs' nameplates, on or off",
	"/mobs role auto, tank or notank - whose job it is to hold them (this character)",
	"/mobs range <spell> - dim by one spell's range; /mobs range auto goes by your spellbook",
	"/mobs sort - loose mobs first, or the order they joined",
	"/mobs rows <1-30>, /mobs scale <0.5-2>, /mobs reset",
	"/mobs on, /mobs off",
	"/mobs report - what the game let the list read (add 'clear' to start over)",
}

local OUTCOMES = {
	"ok", "hidden", "none", "error",
	"near", "mid", "far",
	"safe", "slip", "loose", "held", "onyou", "careful", "unknown",
}

function M:Report()
	local tank, why = self:AmTank()
	self:Print("v%s: enemies %d, plates %d, group %d", self.version, #self.rows, self:CountPlates(), #self.members)
	self:Print("%s (%s)", tank and "Tanking" or "Not tanking", why)
	self:Print("Dimming by: %s", self:ReachText())
	local places = {}
	for name in pairs(self.db.report) do places[#places + 1] = name end
	table.sort(places)
	if #places == 0 then self:Print("Nothing read yet. Fight something first.") end
	for _, name in ipairs(places) do
		local parts = {}
		for kind, t in pairs(self.db.report[name]) do
			local counts = {}
			for _, outcome in ipairs(OUTCOMES) do
				if t[outcome] then counts[#counts + 1] = outcome .. " " .. t[outcome] end
			end
			parts[#parts + 1] = kind .. ": " .. table.concat(counts, ", ")
		end
		table.sort(parts)
		self:Print("%s", Value(name))
		for _, line in ipairs(parts) do self:Print("  %s", line) end
	end
end

function M:CountPlates()
	local n = 0
	for _ in pairs(self.plates) do n = n + 1 end
	return n
end

function M:Command(msg)
	if not self.db then return end
	local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = cmd:lower()
	local db, char = self.db, self.char
	local n = tonumber(rest)
	if cmd == "" or cmd == "help" then
		for _, line in ipairs(HELP) do self:Print("%s", line) end
		return
	elseif cmd == "move" then
		self:SetMoving(not self.moving)
	elseif cmd == "role" then
		local role = rest:lower():gsub("%s+", "")
		if role == "auto" or role == "tank" or role == "notank" then char.role = role end
		local tank, why = self:AmTank()
		self:Print("Role: %s (%s: %s)", Value(char.role), tank and "you're tanking" or "you're not tanking", why)
	elseif cmd == "range" then
		if rest:lower() == "auto" then
			char.range = false
		elseif rest ~= "" then
			local ok, info = pcall(C_Spell.GetSpellInfo, rest)
			local name = ok and type(info) == "table" and info.name
			if not name then
				self:Print("You don't know a spell called %s.", Value(rest))
				return
			end
			char.range = name
		end
		self:Print("Dimming by: %s", Value(char.range or "your spellbook"))
	elseif cmd == "sort" then
		db.sort = not db.sort
		self:Print("Order: %s", Value(db.sort and "loose mobs first" or "as they joined"))
	elseif cmd == "plates" then
		db.plates = not db.plates
		self:MarkPlates()
		self:Print("Nameplate marks: %s", Value(db.plates and "on" or "off"))
	elseif cmd == "rows" then
		if n and n >= 1 and n <= 30 then db.rows = math.floor(n) end
		self:Print("Rows: %s", Value(db.rows))
	elseif cmd == "scale" then
		if n and n >= 0.5 and n <= 2 then
			db.scale = n
			self:PlaceList()
		end
		self:Print("Scale: %s", Value(db.scale))
	elseif cmd == "reset" then
		for _, k in ipairs({ "point", "relPoint", "x", "y", "scale" }) do db[k] = self.DEFAULTS[k] end
		self:PlaceList()
		self:Print("List position reset.")
	elseif cmd == "on" or cmd == "off" then
		db.enabled = cmd == "on"
		if not db.enabled then self:ClearRows() end
		self:Print("The list is %s.", Value(cmd))
	elseif cmd == "report" then
		if rest:lower() == "clear" then
			db.report = {}
			self:Print("Report cleared.")
		else
			self:Report()
		end
	else
		self:Print("Unknown command. Try /mobs help")
	end
end

SLASH_MOBMENTALITY1 = "/mobs"
SLASH_MOBMENTALITY2 = "/mobmentality"
SlashCmdList.MOBMENTALITY = function(msg) M:Command(msg) end
