-- Bar None: /keys

local _, ns = ...
local B = ns.B
local Value = B.Value

local HELP = {
	"/keys - open the window",
	"/keys bind - hover over a spell and press a key",
	"/keys set <key> <spell> - for example: /keys set shift-e Flash of Light, or set mousewheelup ...",
	"/keys clear <key> - take a spell off a key",
	"/keys order <kind> <who> - for example: /keys order heal mouseover target self; /keys order heal default",
	"/keys list - your keys, and exactly what each one casts",
	"/keys on, /keys off - all of your keys at once (this character)",
}

local function KindNames()
	local out = {}
	for _, k in ipairs(B.KINDS) do
		if k.side ~= "none" then out[#out + 1] = k.key end
	end
	return table.concat(out, ", ")
end

function B:OrderCommand(rest)
	local kind, order = rest:lower():match("^(%a*)%s*(.-)$")
	local k = self.KIND[kind] or self.KIND[kind:gsub("s$", "")]
	if not k or k.side == "none" then
		self:Print("Kinds of spell: %s", Value(KindNames()))
		return
	end
	if order == "default" then
		self.db.orders[k.key] = nil
		self:Changed()
	elseif order ~= "" then
		local parsed, bad = B.ParseOrder(k.key, order)
		if not parsed then
			self:Print("%s can't go to %s.", k.label, Value(bad))
			return
		end
		self.db.orders[k.key] = parsed ~= k.default and parsed or nil
		self:Changed()
	end
	self:Print("%s: %s", k.label, Value(B.OrderText(self:KindOrder(k.key))))
end

function B:Command(msg)
	if not self.db then return end
	local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = cmd:lower()
	if cmd == "" then
		self:ToggleWindow()
	elseif cmd == "help" then
		for _, line in ipairs(HELP) do self:Print("%s", line) end
	elseif cmd == "bind" then
		if self.binding then self:StopBinding() else self:StartBinding() end
	elseif cmd == "set" then
		local key, spell = rest:match("^(%S+)%s+(.+)$")
		if not key then
			self:Print("/keys set <key> <spell>")
			return
		end
		local _, text = self:Set(key, spell)
		self:Print("%s", text)
	elseif cmd == "clear" then
		local key = B.ParseKey(rest)
		local bind = key and self:Remove(key)
		self:Print("%s", bind and (B.KeyText(key) .. " no longer casts " .. bind.spell .. ".") or "That key has no spell.")
	elseif cmd == "order" then
		self:OrderCommand(rest)
	elseif cmd == "list" then
		if #self.char.binds == 0 then self:Print("No keys yet. Try /keys bind") end
		for _, bind in ipairs(self.char.binds) do
			self:Print("%s - %s", Value(B.KeyText(bind.key)), self:Macro(bind))
		end
	elseif cmd == "on" or cmd == "off" then
		self.char.enabled = cmd == "on"
		self:Changed()
		self:Print("Your keys are %s.", Value(cmd))
	else
		self:Print("Unknown command. Try /keys help")
	end
end

SLASH_BARNONE1 = "/keys"
SLASH_BARNONE2 = "/barnone"
SlashCmdList.BARNONE = function(msg) B:Command(msg) end
