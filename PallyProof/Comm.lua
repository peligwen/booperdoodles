-- PallyProof: group messages.
-- "PLPWR" carries PallyPower's own protocol (same messages, same format), so PallyPower users see
-- your blessings and auras and can assign you. "PLPRF" carries what PallyPower has no message
-- for: judgement jobs, which paladins run PallyProof, and group members' specs.

local _, ns = ...
local PP = ns.PP

local PREFIX_PP = "PLPWR"
local PREFIX_OWN = "PLPRF"
PP.PREFIX_PP, PP.PREFIX_OWN = PREFIX_PP, PREFIX_OWN

---------------------------------------------------------------------------
-- Sending: a small queue so bursts never hit the client's message throttle.
---------------------------------------------------------------------------
local queue = {}

local function groupChannel()
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance() then return "INSTANCE_CHAT" end
	if IsInRaid() then return "RAID" end
	if IsInGroup() then return "PARTY" end
	return nil
end

local function rawSend(prefix, msg, kind, target)
	local ok, r = pcall(C_ChatInfo.SendAddonMessage, prefix, msg, kind, target)
	if not ok then return "drop" end
	if r == nil or r == true or r == 0 then return "sent" end
	local E = Enum and Enum.SendAddonMessageResult
	if r == false or (E and (r == E.AddonMessageThrottle or r == E.ChannelThrottle)) then return "retry" end
	return "drop"
end

local function pump()
	local item = queue[1]
	if not item then return end
	local kind = item.target and "WHISPER" or groupChannel()
	if not kind or not IsInGroup() then
		table.remove(queue, 1)
		return
	end
	local result = rawSend(item.prefix, item.msg, kind, item.target)
	if result == "retry" then
		item.tries = (item.tries or 0) + 1
		if item.tries < 25 then return end
	end
	table.remove(queue, 1)
end

-- A message already waiting is moved to the back rather than sent twice, so the order
-- (e.g. SELF before FREEASSIGN, which PallyPower relies on) stays the latest one asked for.
local function enqueue(prefix, msg, target)
	for i = #queue, 1, -1 do
		local item = queue[i]
		if item.prefix == prefix and item.msg == msg and item.target == target then table.remove(queue, i) end
	end
	queue[#queue + 1] = { prefix = prefix, msg = msg, target = target }
end

function PP:SendPP(msg, target)
	if self.listenOnly or not IsInGroup() then return end
	enqueue(PREFIX_PP, msg, target)
end

function PP:SendOwn(msg, target)
	if not IsInGroup() then return end
	enqueue(PREFIX_OWN, msg, target)
end

---------------------------------------------------------------------------
-- What you tell the group about yourself (PallyPower's SendSelf, message for message)
---------------------------------------------------------------------------
function PP:SelfString()
	local s = ""
	for b = 1, 6 do
		local rank = self.BLESSINGS[b] and self:BlessingRank(b) or 0
		s = s .. (rank > 0 and string.format("%x%x", rank, 0) or "nn")
	end
	s = s .. "@"
	for c = 1, self.MAX_CLASSES do
		local b = self:Explicit(self.player, c)
		s = s .. (b > 0 and tostring(b) or "n")
	end
	return s
end

function PP:AuraString()
	local s = ""
	for a = 1, self.MAX_AURAS do
		local rank = self:AuraRank(a)
		s = s .. (rank > 0 and string.format("%x%x", rank, 0) or "nn")
	end
	return s .. "@" .. tostring(self:MyAura())
end

function PP:SendSelfInfo(target)
	if not IsInGroup() then return end
	if self:IsLeader(self.player) then self:SendPP("PPLEADER " .. self.player, target) end
	if not self.isPaladin then return end
	self:SendPP("SELF " .. self:SelfString(), target)
	self:SendPP("ASELF " .. self:AuraString(), target)
	local entries = {}
	local mine = self.char.personal[self.player]
	if mine then
		for c, targets in pairs(mine) do
			for tname, b in pairs(targets) do
				if type(b) == "number" and b > 0 then
					entries[#entries + 1] = string.format("%s %d %s %d", PP.Wire(self.player), c, PP.Wire(tname), b)
				end
			end
		end
	end
	for i = 1, #entries, 5 do
		self:SendPP("NASSIGN " .. table.concat(entries, "@", i, math.min(i + 4, #entries)), target)
	end
	self:SendPP("FREEASSIGN " .. (self.db.freeAssign and "YES" or "NO") .. " | SYMCOUNT " .. self:SymbolCount() .. " | COOLDOWNS:n:n:n:n", target)
	self:SendOwn(self:HelloString(), target)
	self:SendOwn("JUDGE " .. PP.Wire(self.player) .. " " .. self:MyJudge(), target)
	if self.ShareOwnSpec then self:ShareOwnSpec(true, target) end
end

-- "HELLO <version> [pp|ns]": pp = PallyPower is running too (PallyProof only listens),
-- ns = spec blessings turned off (others shouldn't count on this paladin for spec exceptions).
function PP:HelloString()
	local flags = self.listenOnly and " pp" or ((self.db and self.db.specs == false) and " ns" or "")
	return "HELLO " .. self.version .. flags
end

-- On joining a group / reloading in one: say hello and ask everyone for theirs.
function PP:Announce()
	if not IsInGroup() then return end
	self:UpdateRoster()
	self:SendSelfInfo()
	self:SendPP("REQ")
	self:SendOwn("JREQ")
end

---------------------------------------------------------------------------
-- Telling the group about changes
---------------------------------------------------------------------------
function PP:RowString(name)
	local s = ""
	for c = 1, self.MAX_CLASSES do
		local b = self:Explicit(name, c)
		s = s .. (b > 0 and tostring(b) or "n")
	end
	return s
end

function PP:BroadcastRow(name) self:SendPP("PASSIGN " .. name .. "@" .. self:RowString(name)) end
function PP:BroadcastAura(name) self:SendPP("AASSIGN " .. name .. " " .. (self.char.aura[name] or 0)) end
function PP:BroadcastJudge(name) self:SendOwn("JUDGE " .. PP.Wire(name) .. " " .. (self.char.judge[name] or 0)) end
function PP:BroadcastJudgeAll() self:SendOwn("JCLEAR") end
function PP:BroadcastPersonal(pname, c, tname)
	self:SendPP(string.format("NASSIGN %s %d %s %d", PP.Wire(pname), c, PP.Wire(tname), self:Personal(pname, c, tname)))
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function infoFor(self, name)
	local info = self.pallys[name]
	if not info then
		info = {}
		self.pallys[name] = info
	end
	return info
end

-- Same rule as PallyPower: you may change your own assignments; the leader and
-- assistants may change anyone's; others only if that paladin allows it.
function PP:MayChange(sender, name)
	if name == sender then return true end
	if self:IsLeader(sender) then return true end
	if name == self.player then return self.db.freeAssign == true end
	local info = self.pallys[name]
	return info ~= nil and info.freeassign == true
end

local function parseRow(self, digits)
	local row = {}
	for c = 1, self.MAX_CLASSES do
		row[c] = tonumber(digits:sub(c, c)) or 0
	end
	return row
end

local function parseRanks(s, count)
	local ranks = {}
	for i = 1, count do
		local ch = s:sub(i * 2 - 1, i * 2 - 1)
		if ch ~= "" and ch ~= "n" then ranks[i] = tonumber(ch, 16) or 0 end
	end
	return ranks
end

function PP:ParsePP(sender, msg, fromMe)
	if msg == "REQ" then
		if fromMe then return end
		-- PallyPower replies by whisper unless the asker is a leader (or in a queued raid).
		if (IsInRaid() and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance()) or self:IsLeader(sender) then
			self:SendSelfInfo()
		else
			self:SendSelfInfo(sender)
		end
		return
	end

	local ranks, digits = msg:match("^SELF ([0-9a-fn]*)@([0-9n]*)")
	if ranks then
		if not fromMe then
			local info = infoFor(self, sender)
			info.ranks = parseRanks(ranks, 6)
			info.addon = info.addon or "PallyPower"
			info.seen = GetTime()
		end
		self.char.assign[sender] = parseRow(self, digits)
		return
	end

	local auraRanks, aura = msg:match("^ASELF ([0-9a-fn]*)@([0-9n]*)")
	if auraRanks then
		if not fromMe then infoFor(self, sender).auraRanks = parseRanks(auraRanks, self.MAX_AURAS) end
		self.char.aura[sender] = tonumber(aura) or 0
		return
	end

	local name, c, b = msg:match("^ASSIGN (.+) (%d+) (%d+)%s*$")
	if name then
		name, c, b = self:NormalizeName(name), tonumber(c), tonumber(b)
		if name and c >= 1 and c <= self.MAX_CLASSES and self:MayChange(sender, name) then
			local row = self.char.assign[name] or {}
			row[c] = b
			self.char.assign[name] = row
		end
		return
	end

	local pname, pdigits = msg:match("^PASSIGN (.+)@([0-9n]*)")
	if pname then
		pname = self:NormalizeName(pname)
		if pname and self:MayChange(sender, pname) then self.char.assign[pname] = parseRow(self, pdigits) end
		return
	end

	local mname, mb = msg:match("^MASSIGN (.+) (%d+)%s*$")
	if mname then
		mname, mb = self:NormalizeName(mname), tonumber(mb)
		if mname and self:MayChange(sender, mname) then
			local row = {}
			for i = 1, self.MAX_CLASSES do row[i] = mb end
			self.char.assign[mname] = row
		end
		return
	end

	if msg:sub(1, 8) == "NASSIGN " then
		for entry in (msg:sub(9) .. "@"):gmatch("([^@]*)@") do
			local p, nc, t, nb = entry:match("^(%S+) (%d+) (%S+) (%d+)$")
			if p then
				p = self:NormalizeName(PP.Unwire(p))
				t = PP.Unwire(t)
				nc, nb = tonumber(nc), tonumber(nb)
				if p and nc >= 1 and nc <= self.MAX_CLASSES and self:MayChange(sender, p) then
					self.char.personal[p] = self.char.personal[p] or {}
					self.char.personal[p][nc] = self.char.personal[p][nc] or {}
					self.char.personal[p][nc][t] = (nb > 0) and nb or nil
				end
			end
		end
		return
	end

	local aname, aa = msg:match("^AASSIGN (.+) (%d+)%s*$")
	if aname then
		aname = self:NormalizeName(aname)
		if aname and self:MayChange(sender, aname) then self.char.aura[aname] = tonumber(aa) or 0 end
		return
	end

	if msg:sub(1, 5) == "CLEAR" then
		local skipAuras = msg:find("SKIP") ~= nil
		local who
		if self:IsLeader(sender) then
			who = nil -- everyone
		elseif self.db.freeAssign then
			who = self.player
		else
			return
		end
		for n in pairs(self.char.assign) do
			if not who or n == who then self.char.assign[n] = nil end
		end
		for n in pairs(self.char.personal) do
			if not who or n == who then self.char.personal[n] = nil end
		end
		if not skipAuras then
			for n in pairs(self.char.aura) do
				if not who or n == who then self.char.aura[n] = 0 end
			end
		end
		return
	end

	if msg:find("^FREEASSIGN") and not fromMe then
		infoFor(self, sender).freeassign = msg:find("^FREEASSIGN YES") ~= nil
		return
	end
	-- PPLEADER, SYMCOUNT, COOLDOWNS: nothing PallyProof needs (leaders come from the roster).
end

function PP:ParseOwn(sender, msg)
	local ver, flags = msg:match("^HELLO (%S+)%s*(%S*)")
	if ver then
		local info = infoFor(self, sender)
		info.version = ver
		info.addon = (flags == "pp") and "PallyPower" or "PallyProof"
		info.specs = (flags ~= "ns")
		return
	end
	local sname, tree = msg:match("^SPEC (%S+) (%d)%s*$")
	if sname then
		if self.OnSpecMessage then self:OnSpecMessage(sender, self:NormalizeName(PP.Unwire(sname)), tonumber(tree)) end
		return
	end
	if msg == "JREQ" then
		self:SendOwn(self:HelloString())
		self:SendOwn("JUDGE " .. PP.Wire(self.player) .. " " .. self:MyJudge())
		if self.ShareOwnSpec then self:ShareOwnSpec(true) end
		if self.ShareKnownSpecs then self:ShareKnownSpecs() end
		if self:IsLeader(self.player) then
			for name, r in pairs(self.char.judge) do
				if name ~= self.player and self.byName[name] then
					self:SendOwn("JUDGE " .. PP.Wire(name) .. " " .. r)
				end
			end
		end
		return
	end
	local wname, r = msg:match("^JUDGE (%S+) (%d+)%s*$")
	if wname then
		local name = self:NormalizeName(PP.Unwire(wname))
		r = tonumber(r)
		if name and r and r >= 0 and r <= self.MAX_JUDGE and self:MayChange(sender, name) then
			self.char.judge[name] = (r > 0) and r or nil
		end
		return
	end
	if msg == "JCLEAR" and self:IsLeader(sender) then
		wipe(self.char.judge)
	end
end

local lastRosterRefresh = 0
PP:On("CHAT_MSG_ADDON", function(self, prefix, msg, dist, source)
	if prefix ~= PREFIX_PP and prefix ~= PREFIX_OWN then return end
	if dist ~= "PARTY" and dist ~= "RAID" and dist ~= "INSTANCE_CHAT" and dist ~= "WHISPER" then return end
	if type(msg) ~= "string" or type(source) ~= "string" or not self.char then return end
	local sender = self:NormalizeName(Ambiguate(source, "none"))
	if not sender then return end
	local fromMe = (sender == self.player)
	-- Your own echo is skipped, except PallyPower's when it runs beside PallyProof (that is how
	-- PallyProof learns what you set in PallyPower).
	if fromMe and not (self.listenOnly and prefix == PREFIX_PP) then return end
	-- Only group members count (PallyPower also accepts whispers from strangers).
	if not fromMe and not self.byName[sender] then
		if GetTime() - lastRosterRefresh > 1 then
			lastRosterRefresh = GetTime()
			self:UpdateRoster()
		end
		if not self.byName[sender] then return end
	end
	local ok
	if prefix == PREFIX_PP then
		ok = pcall(self.ParsePP, self, sender, msg, fromMe)
	else
		ok = pcall(self.ParseOwn, self, sender, msg)
	end
	if ok then self:MarkDirty() end -- malformed messages are ignored
end)

---------------------------------------------------------------------------
function PP:InitComm()
	pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX_PP)
	pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX_OWN)
	local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
	self.listenOnly = PP.flag(isLoaded, false, "PallyPower")
	if self.listenOnly then
		self:Print("PallyPower is also enabled, so PallyProof will only listen and not send. Disable PallyPower to let PallyProof speak for you.")
	end
	C_Timer.NewTicker(0.2, pump)
	C_Timer.After(3, function() self:Announce() end)
end

PP:On("GROUP_JOINED", function(self)
	C_Timer.After(2, function() self:Announce() end)
end)

PP:On("GROUP_LEFT", function(self)
	wipe(queue)
	self:ForgetOthers()
	self:UpdateRoster()
end)

-- Re-send your ranks when you learn a new blessing or aura rank.
local lastSelf
PP:On("SPELLS_CHANGED", function(self)
	if not self.char or not self.isPaladin then return end
	C_Timer.After(3, function()
		local s = self:SelfString() .. self:AuraString()
		if s ~= lastSelf then
			lastSelf = s
			if IsInGroup() then self:SendSelfInfo() end
		end
	end)
end)
