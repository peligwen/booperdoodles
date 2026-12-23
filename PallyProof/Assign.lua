-- PallyProof: who blesses what, auto-assignment and the chat report.

local _, ns = ...
local PP = ns.PP

---------------------------------------------------------------------------
-- Paladins in the group
---------------------------------------------------------------------------
function PP:Paladins()
	local list, seen = {}, {}
	local function add(name)
		if name and not seen[name] then
			seen[name] = true
			list[#list + 1] = name
		end
	end
	if self.isPaladin then add(self.player) end
	for _, u in ipairs(self.roster) do
		if u.class == "PALADIN" then add(u.name) end
	end
	table.sort(list)
	return list
end

-- "PallyProof", "PallyPower" or nil (no addon seen)
function PP:AddonOf(name)
	if name == self.player then return self.listenOnly and "PallyPower" or "PallyProof" end
	local info = self.pallys[name]
	return info and info.addon or nil
end

-- What a paladin can cast. Unknown paladins (no addon) are assumed to have the trained blessings.
function PP:PaladinKnows(name, b)
	if name == self.player then return self:KnowsBlessing(b) end
	local info = self.pallys[name]
	if info and info.ranks then return (info.ranks[b] or 0) > 0 end
	return b == 1 or b == 2 or b == 3 or b == 5
end

function PP:PaladinKnowsAura(name, a)
	if name == self.player then return self:KnowsAura(a) end
	local info = self.pallys[name]
	if info and info.auraRanks then return (info.auraRanks[a] or 0) > 0 end
	return a ~= 7 -- Sanctity is a talent
end

---------------------------------------------------------------------------
-- Class assignments. A paladin either has an explicit row (set by them, the
-- leader, PallyPower or the Auto-assign button) or follows the automatic plan.
---------------------------------------------------------------------------
function PP:Explicit(name, c)
	local row = self.char.assign[name]
	local b = row and row[c]
	return (type(b) == "number" and b > 0) and b or 0
end

function PP:HasRow(name)
	local row = self.char.assign[name]
	if not row then return false end
	for c = 1, self.MAX_CLASSES do
		if (row[c] or 0) > 0 then return true end
	end
	return false
end

-- The blessing order for a class. Shamans, druids and paladins follow the spec most of them
-- have in the group (two Enhancement shamans: Might is the class blessing); a tie or unknown
-- specs keep the class's usual order. kinds: from GroupKinds().
function PP:ClassPriority(c, kinds)
	local default = self.MANA_CLASSES[c] and self.PRIORITY_MANA or self.PRIORITY_NOMANA
	if not kinds or not self.HYBRIDS[self.CLASS_TOKENS[c]] then return default end
	local melee, rest = 0, 0
	for _, u in ipairs(self.roster) do
		if u.classID == c then
			local k = kinds[u.name]
			if k and k.kind == "melee" then melee = melee + 1 else rest = rest + 1 end
		end
	end
	return (melee > rest) and self.PRIORITY_MELEE or default
end

function PP:KindPriority(kind) return (kind == "melee") and self.PRIORITY_MELEE or self.PRIORITY_MANA end

-- Plans blessings per class. planner(name) says whether a paladin may be given
-- blessings; everyone else keeps their own row and counts as already covering it.
function PP:ComputePlan(planner, kinds)
	local pals = self:Paladins()
	local plan = {}
	for _, n in ipairs(pals) do plan[n] = {} end
	for c = 1, self.MAX_CLASSES do
		local covered, avail = {}, {}
		for _, n in ipairs(pals) do
			if planner(n) then
				avail[#avail + 1] = n
				plan[n][c] = 0
			else
				local b = self:Explicit(n, c)
				plan[n][c] = b
				if b > 0 then covered[b] = true end
			end
		end
		local prio = self:ClassPriority(c, kinds)
		for i, b in ipairs(prio) do
			if not covered[b] and #avail > 0 then
				-- Pick the paladin who can do the fewest of the blessings still needed,
				-- so versatile paladins stay free for the rest. Ties go by name.
				local best, bestFlex, bestIdx
				for idx, n in ipairs(avail) do
					if self:PaladinKnows(n, b) then
						local flex = 0
						for j = i + 1, #prio do
							if not covered[prio[j]] and self:PaladinKnows(n, prio[j]) then flex = flex + 1 end
						end
						if not best or flex < bestFlex then best, bestFlex, bestIdx = n, flex, idx end
					end
				end
				if best then
					plan[best][c] = b
					covered[b] = true
					table.remove(avail, bestIdx)
				end
			end
		end
	end
	return plan
end

-- The plan everyone's PallyProof works out the same way: PallyProof users without
-- a row are planned around whatever PallyPower users and the leader have set.
function PP:AutoPlan(kinds)
	return self:ComputePlan(function(n)
		return self:AddonOf(n) == "PallyProof" and not self:HasRow(n)
	end, kinds or self:GroupKinds())
end

-- Blessing a paladin gives a class, and whether it came from the automatic plan.
function PP:ClassBlessing(name, c, plan)
	if self:HasRow(name) or self:AddonOf(name) ~= "PallyProof" then return self:Explicit(name, c), false end
	plan = plan or self.plan or self:AutoPlan()
	return (plan[name] and plan[name][c]) or 0, true
end

function PP:Personal(pname, c, tname)
	local p = self.char.personal[pname]
	p = p and p[c]
	local b = p and p[tname]
	return (type(b) == "number" and b > 0) and b or 0
end

-- Spec exceptions. When a shaman, druid or paladin's spec wants a blessing their class isn't
-- getting (an Enhancement shaman when shamans get Wisdom), the PallyProof paladin whose blessing
-- they want least gives them the wanted one instead, as a normal blessing. Every PallyProof
-- works this out the same way, so two paladins never both switch. Personal blessings set by
-- hand (or in PallyPower) are left alone. Returns swaps[paladin][player] = blessing.
function PP:SpecSwaps(plan, kinds)
	local swaps = {}
	if not kinds or not next(kinds) then return swaps end
	local pals = self:Paladins()
	local follows = {}
	for _, p in ipairs(pals) do follows[p] = self:FollowsSpecs(p) end
	for _, u in ipairs(self.roster) do
		local k, c = kinds[u.name], u.classID
		if k and c then
			local want = self:KindPriority(k.kind)
			local rank = {}
			for i, b in ipairs(want) do rank[b] = i end
			local give, count, free = {}, {}, {}
			for _, p in ipairs(pals) do
				local manual = self:Personal(p, c, u.name)
				local b = (manual > 0) and manual or (self:ClassBlessing(p, c, plan))
				give[p] = b
				if b > 0 then count[b] = (count[b] or 0) + 1 end
				free[p] = follows[p] and manual == 0 and b > 0
			end
			for i, w in ipairs(want) do
				if not count[w] then
					-- A doubled-up blessing is worth nothing to them; otherwise the one ranked lowest.
					local best, worst
					for _, p in ipairs(pals) do
						if free[p] and self:PaladinKnows(p, w) then
							local b = give[p]
							local r = (count[b] > 1) and 99 or (rank[b] or 99)
							if r > i and (not best or r > worst) then best, worst = p, r end
						end
					end
					if best then
						local old = give[best]
						count[old] = (count[old] > 1) and (count[old] - 1) or nil
						count[w], give[best], free[best] = 1, w, false
						swaps[best] = swaps[best] or {}
						swaps[best][u.name] = w
					end
				end
			end
		end
	end
	return swaps
end

-- Both the HUD and the assignment window need the same plan. Revisit
-- form/role hints periodically even if the client missed a change event.
function PP:GroupPlan(force)
	local now = GetTime()
	if force or self.planDirty or not self.plan or now >= (self.planUntil or 0) then
		local kinds = self:GroupKinds()
		local plan = self:AutoPlan(kinds)
		local swaps = self:SpecSwaps(plan, kinds)
		self.kinds, self.plan, self.swaps = kinds, plan, swaps
		self.planDirty, self.planUntil = false, now + 2
	end
	return self.kinds, self.plan, self.swaps
end

-- The blessing *you* owe this group member, and where that came from.
function PP:MyBlessingFor(entry)
	if not entry.classID then return 0 end
	local o = self:Personal(self.player, entry.classID, entry.name)
	if o > 0 then return o, "personal" end
	local s = self.swaps and self.swaps[self.player] and self.swaps[self.player][entry.name]
	if s then return s, "spec" end
	local b, auto = self:ClassBlessing(self.player, entry.classID)
	return b, auto and "auto" or "assigned"
end

function PP:MyAura() return self.char.aura[self.player] or 0 end
function PP:MyJudge() return self.char.judge[self.player] or 0 end

---------------------------------------------------------------------------
-- Changing assignments (local copy + tell the group)
---------------------------------------------------------------------------
function PP:SetRow(name, row)
	local copy = {}
	for c = 1, self.MAX_CLASSES do copy[c] = row[c] or 0 end
	self.char.assign[name] = copy
	if self.BroadcastRow then self:BroadcastRow(name) end
	self:MarkDirty()
end

function PP:SetClassBlessing(name, c, b)
	local row = {}
	for i = 1, self.MAX_CLASSES do row[i] = (self:ClassBlessing(name, i)) end
	row[c] = b
	self:SetRow(name, row)
end

function PP:SetAllClasses(name, b)
	local row = {}
	for i = 1, self.MAX_CLASSES do row[i] = b end
	self:SetRow(name, row)
end

function PP:SetAura(name, a)
	self.char.aura[name] = a
	if self.BroadcastAura then self:BroadcastAura(name) end
	self:MarkDirty()
end

function PP:SetJudge(name, r)
	self.char.judge[name] = r
	if self.BroadcastJudge then self:BroadcastJudge(name) end
	self:MarkDirty()
end

function PP:SetPersonal(pname, c, tname, b)
	self.char.personal[pname] = self.char.personal[pname] or {}
	self.char.personal[pname][c] = self.char.personal[pname][c] or {}
	self.char.personal[pname][c][tname] = (b and b > 0) and b or nil
	if self.BroadcastPersonal then self:BroadcastPersonal(pname, c, tname) end
	self:MarkDirty()
end

-- Forget everyone else when leaving a group. Your blessing rows were for that group, so you go
-- back to automatic; your aura and judgement choices stay.
function PP:ForgetOthers()
	for _, key in ipairs({ "assign", "personal", "aura", "judge" }) do
		for name in pairs(self.char[key]) do
			if name ~= self.player then self.char[key][name] = nil end
		end
	end
	self.char.assign[self.player] = nil
	self.char.personal[self.player] = nil
	self.manualTank = nil
	wipe(self.pallys)
	self:MarkDirty()
end

---------------------------------------------------------------------------
-- Auto-assign button: blessings, auras and judgements for every paladin you control
---------------------------------------------------------------------------
local function isTank(self, name)
	local u = self.byName[name]
	if name == self.player then return self:IsTank() == true end
	return u and u.raidRole == "MAINTANK"
end

function PP:AutoAssign()
	local pals = self:Paladins()
	if #pals == 0 then
		self:Print("no paladins to assign.")
		return
	end
	local skipped = {}
	local plan = self:ComputePlan(function(n) return self:CanControl(n) end, self:GroupKinds())
	for _, n in ipairs(pals) do
		if self:CanControl(n) then
			self:SetRow(n, plan[n])
		else
			skipped[#skipped + 1] = n
		end
	end
	-- Auras: one each, no doubles.
	local usedAura = {}
	for _, n in ipairs(pals) do
		if not self:CanControl(n) and (self.char.aura[n] or 0) > 0 then usedAura[self.char.aura[n]] = true end
	end
	for _, n in ipairs(pals) do
		if self:CanControl(n) then
			local pick = 0
			for _, a in ipairs(self.AURA_AUTO_ORDER) do
				if not usedAura[a] and self:PaladinKnowsAura(n, a) then pick = a break end
			end
			if pick > 0 then usedAura[pick] = true end
			self:SetAura(n, pick)
		end
	end
	-- Judgements: Wisdom, Light, Crusader, skipping tanks (they judge Fury to taunt).
	local usedJudge = {}
	for _, n in ipairs(pals) do
		if not self:CanControl(n) and (self.char.judge[n] or 0) > 0 then usedJudge[self.char.judge[n]] = true end
	end
	for _, n in ipairs(pals) do
		if self:CanControl(n) then
			local pick = 0
			if not isTank(self, n) then
				for _, r in ipairs(self.JUDGE_AUTO_ORDER) do
					if not usedJudge[r] then pick = r break end
				end
			end
			if pick > 0 then usedJudge[pick] = true end
			self:SetJudge(n, pick)
		end
	end
	if #skipped > 0 then
		self:Print("left alone (not yours to change): " .. table.concat(skipped, ", ") .. ". Ask for raid assist to assign everyone.")
	end
	self:Print("assignments done. Hit Report to post them.")
end

function PP:ClearAssignments()
	if IsInGroup() and self:IsLeader(self.player) then
		for _, n in ipairs(self:Paladins()) do
			self.char.assign[n] = nil
			self.char.aura[n] = nil
			self.char.judge[n] = nil
			self.char.personal[n] = nil
		end
		if self.SendPP then self:SendPP("CLEAR") end
		if self.BroadcastJudgeAll then self:BroadcastJudgeAll() end
	else
		self:SetRow(self.player, {})
		self:SetAura(self.player, 0)
		self:SetJudge(self.player, 0)
		self.char.personal[self.player] = nil
	end
	self:MarkDirty()
end

---------------------------------------------------------------------------
-- Chat report
---------------------------------------------------------------------------
function PP:ReportLines()
	local lines = {}
	local present = {}
	for _, u in ipairs(self.roster) do
		if u.classID then present[u.classID] = true end
	end
	if not next(present) then
		for c = 1, self.MAX_CLASSES do present[c] = true end
	end
	local kinds = self:GroupKinds()
	local plan = self:AutoPlan(kinds)
	local swaps = self:SpecSwaps(plan, kinds)
	for _, n in ipairs(self:Paladins()) do
		local byBlessing, order = {}, {}
		local anyAuto = false
		for c = 1, self.MAX_CLASSES do
			if present[c] then
				local b, auto = self:ClassBlessing(n, c, plan)
				anyAuto = anyAuto or (auto and b > 0)
				if b > 0 and self.BLESSINGS[b] then
					if not byBlessing[b] then
						byBlessing[b] = {}
						order[#order + 1] = b
					end
					table.insert(byBlessing[b], c)
				end
			end
		end
		local npresent = 0
		for _ in pairs(present) do npresent = npresent + 1 end
		local parts = {}
		for _, b in ipairs(order) do
			local classes = byBlessing[b]
			local who
			if #classes == npresent then
				who = "everyone"
			else
				local short = {}
				for _, c in ipairs(classes) do short[#short + 1] = self.CLASS_SHORT[c] end
				who = table.concat(short, " ")
			end
			parts[#parts + 1] = self.BLESSINGS[b].label .. ": " .. who
		end
		local line = n .. " - " .. (#parts > 0 and table.concat(parts, "; ") or "no blessings")
		local a = self.char.aura[n] or 0
		if a > 0 then line = line .. " | Aura: " .. self.AURAS[a].label end
		local j = self.char.judge[n] or 0
		if j > 0 then line = line .. " | Judge: " .. self.JUDGEMENTS[j].label end
		if anyAuto then line = line .. " (auto)" end
		lines[#lines + 1] = line
		-- personal exceptions
		local p = self.char.personal[n]
		if p then
			for _, targets in pairs(p) do
				for tname, b in pairs(targets) do
					if type(b) == "number" and self.BLESSINGS[b] and self.byName[tname] then
						lines[#lines + 1] = "  " .. n .. " -> " .. tname .. ": " .. self.BLESSINGS[b].label
					end
				end
			end
		end
		-- spec exceptions
		local names = {}
		for tname in pairs(swaps[n] or {}) do names[#names + 1] = tname end
		table.sort(names)
		for _, tname in ipairs(names) do
			local k = kinds[tname]
			lines[#lines + 1] = "  " .. n .. " -> " .. tname .. ": " .. self.BLESSINGS[swaps[n][tname]].label
				.. " (" .. ((k and (k.spec or k.short)) or "spec") .. ")"
		end
	end
	return lines
end

function PP:Report()
	local lines = self:ReportLines()
	if #lines == 0 then
		self:Print("nothing to report: no paladins in the group.")
		return
	end
	table.insert(lines, 1, "PallyProof assignments:")
	local channel
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance() then
		channel = "INSTANCE_CHAT"
	elseif IsInRaid() then
		channel = "RAID"
	elseif IsInGroup() then
		channel = "PARTY"
	end
	if not channel then
		for _, l in ipairs(lines) do self:Print(l) end
		return
	end
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
	for i, l in ipairs(lines) do
		C_Timer.After((i - 1) * 0.3, function()
			local ok, err = pcall(send, l:sub(1, 250), channel)
			if not ok then self:Print("could not post to chat: " .. tostring(err)) end
		end)
	end
end
