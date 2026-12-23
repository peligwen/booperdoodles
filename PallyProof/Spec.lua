-- PallyProof: your talent spec, from whichever tree has the most points.
-- Righteous Fury follows it on "auto" (Protection = tank), and the Unsealed Wrath counter
-- only shows for Retribution. Re-checked whenever you swap specs or change talents.

local _, ns = ...
local PP = ns.PP
local safe, issecret = PP.safe, PP.issecret

PP.SPEC_TABS = { "HOLY", "PROT", "RET" } -- paladin talent trees, in game order
PP.SPEC_NAMES = { HOLY = "Holy", PROT = "Protection", RET = "Retribution" }
PP.SPEC_SHORT = { HOLY = "Holy", PROT = "Prot", RET = "Ret" }

-- Which dual-spec talent group is active (nil if the client won't say).
function PP:TalentGroup()
	local g = safe(_G.GetActiveTalentGroup, false, false)
	if type(g) ~= "number" and C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
		g = safe(C_SpecializationInfo.GetActiveSpecGroup, false)
	end
	if type(g) ~= "number" then g = safe(_G.GetActiveSpecGroup, false) end
	return type(g) == "number" and g or nil
end

-- Points in one tree: the sum of its talents' ranks, or else the tree's own total.
local function treePoints(tab, group)
	local n = safe(_G.GetNumTalents, tab, false, false)
	if type(n) == "number" and n > 0 then
		local sum, seen = 0, false
		for i = 1, n do
			local name, _, _, _, rank = safe(_G.GetTalentInfo, tab, i, false, false, group)
			if name ~= nil and type(rank) == "number" then sum, seen = sum + rank, true end
		end
		if seen then return sum end
	end
	-- Classic order: name, icon, pointsSpent, ...  Later clients: id, name, description, icon, pointsSpent, ...
	local a, _, c, _, e = safe(_G.GetTalentTabInfo, tab, false, false, group)
	if type(a) == "number" and type(e) == "number" then return e end
	if type(a) == "string" and type(c) == "number" then return c end
	return nil
end

-- Forever keeps the classic trees on the modern trait system: a talent config (yours, or the
-- player you're inspecting) holds one trait tree for the class, and the three classic trees are
-- groups inside it. Returns the points in each tree in game order, and the trees' names.
-- english: the class's tree names in game order; a group is matched to its tree by name when
-- all three names match (an English client), otherwise by the tree order the game gives.
local function startsWith(s, word) return s:lower():sub(1, #word) == word:lower() end

function PP:TraitTreePoints(config, english)
	local T = C_Traits
	if type(config) ~= "number" or not (T and T.GetConfigInfo and T.GetGroupDisplayInfoByTreeID) then return nil end
	local info = safe(T.GetConfigInfo, config)
	local tree = type(info) == "table" and type(info.treeIDs) == "table" and info.treeIDs[1]
	if type(tree) ~= "number" then return nil end
	local groups = safe(T.GetGroupDisplayInfoByTreeID, tree)
	if type(groups) ~= "table" then return nil end
	local list = {}
	for _, g in ipairs(groups) do
		if type(g) == "table" and type(g.groupID) == "number" then list[#list + 1] = g end
	end
	if #list < 3 then return nil end
	table.sort(list, function(a, b) return (tonumber(a.orderIndex) or 0) < (tonumber(b.orderIndex) or 0) end)
	local ids, wanted = {}, {}
	for i, g in ipairs(list) do ids[i], wanted[g.groupID] = g.groupID, true end
	-- Points spent per group: the group's own count, else the ranks bought in its talents.
	-- A group with nothing spent is left out of the count's answer: 0.
	local spent, readable = {}, false
	local cur = T.GetGroupCurrencyInfo and safe(T.GetGroupCurrencyInfo, config, ids)
	if type(cur) == "table" then
		readable = true
		for _, c in ipairs(cur) do
			local ci = type(c) == "table" and type(c.currencyInfos) == "table" and c.currencyInfos[1]
			local n = type(ci) == "table" and ci.spent
			if type(n) == "number" and not issecret(n) and wanted[c.traitNodeGroupID] then spent[c.traitNodeGroupID] = n end
		end
	end
	if not next(spent) and T.GetTreeNodes and T.GetNodeInfo then
		local nodes = safe(T.GetTreeNodes, tree)
		local sums, seen = {}, false
		for _, nodeID in ipairs(type(nodes) == "table" and nodes or {}) do
			local n = safe(T.GetNodeInfo, config, nodeID)
			if type(n) == "table" then
				seen = true
				local r = n.ranksPurchased
				if type(r) ~= "number" then r = n.activeRank end
				if type(r) == "number" and not issecret(r) and r > 0 and type(n.groupIDs) == "table" then
					for _, gid in ipairs(n.groupIDs) do
						if wanted[gid] then sums[gid] = (sums[gid] or 0) + r end
					end
				end
			end
		end
		if seen then spent, readable = sums, true end
	end
	if not readable then return nil end
	local slot, names, matched = {}, {}, {}
	for i, g in ipairs(list) do
		local name = type(g.displayName) == "string" and not issecret(g.displayName) and g.displayName or nil
		for tab, word in ipairs(english or {}) do
			if name and startsWith(name, word) and not matched[tab] then slot[i], matched[tab] = tab, true break end
		end
		names[i] = name or "?"
	end
	local pts, byName = { 0, 0, 0 }, slot[1] and slot[2] and slot[3]
	for i, g in ipairs(list) do
		local tab = byName and slot[i] or (i <= 3 and i or nil)
		if tab then pts[tab] = spent[g.groupID] or 0 end
	end
	return pts, names
end

-- Which tree has the most points: 1-3, or nil when none leads (no points, a tie).
function PP.LeadingTree(pts)
	if type(pts) ~= "table" then return nil end
	local best, bestN, tie = nil, 0, false
	for i = 1, 3 do
		local n = pts[i] or 0
		if n > bestN then
			best, bestN, tie = i, n, false
		elseif n == bestN and bestN > 0 then
			tie = true
		end
	end
	return (not tie) and best or nil
end

local function traitPoints()
	local CT = C_ClassTalents
	local config = CT and CT.GetActiveConfigID and safe(CT.GetActiveConfigID)
	if type(config) ~= "number" then return nil end
	return PP:TraitTreePoints(config, { "Holy", "Protection", "Retribution" })
end

-- { holy, prot, ret } points in the active spec, or nil if the client won't say.
function PP:TalentPoints()
	local tp, names = traitPoints()
	if tp then
		self.talentSource, self.talentNames = "traits", names
		return tp
	end
	self.talentSource = nil
	local tabs = safe(_G.GetNumTalentTabs, false, false)
	if type(tabs) ~= "number" or tabs < 3 then return nil end
	local group = self:TalentGroup()
	local pts = {}
	for tab = 1, 3 do
		local p = treePoints(tab, group)
		if not p then return nil end
		pts[tab] = p
	end
	self.talentSource = "tabs"
	return pts
end

-- "HOLY" / "PROT" / "RET" for the tree with the most points; nil when none leads
-- (no talents yet, a tie, or the client won't say).
local specCache, specAt, specDirty = nil, -100, true
function PP:Spec()
	local now = GetTime()
	if specDirty or (specCache == nil and now - specAt > 5) then
		specDirty, specAt, specCache = false, now, nil
		local pts = self:TalentPoints()
		self.specPoints = pts
		local best = PP.LeadingTree(pts)
		if best then specCache = self.SPEC_TABS[best] end
	end
	return specCache
end

function PP:SpecName() local s = self:Spec(); return s and self.SPEC_NAMES[s] end

-- Talents changed or you swapped specs: look again. A dual-spec swap (the swap event, or the
-- same number of points now leading in another tree) gets a line in chat; spending points one
-- at a time at a trainer doesn't.
local lastSpec, lastTotal, swappedAt = nil, nil, -100
local function total(pts) return pts and (pts[1] + pts[2] + pts[3]) or nil end

function PP:CheckSpec()
	specDirty = true
	local spec = self:Spec()
	local n = total(self.specPoints)
	if spec and lastSpec and spec ~= lastSpec then
		self:OnSpecChanged(spec, GetTime() - swappedAt < 5 or n == lastTotal)
	end
	if spec then lastSpec = spec end
	if n then lastTotal = n end
	if self.ShareOwnSpec then self:ShareOwnSpec() end
	self:MarkDirty()
end

function PP:OnSpecChanged(spec, announce)
	self.manualTank = nil -- "you cast it yourself" was for the old spec
	if self.LayoutHUD then self:LayoutHUD() end
	if not announce or not self.isPaladin or not self.db then return end
	local rf = self:RFName()
	if not rf or not self:KnowsName(rf) then return end
	local name, role = self.SPEC_NAMES[spec], self.db.role
	if role == "tank" or role == "notank" then
		self:Print(name .. " spec. Righteous Fury stays " .. (role == "tank" and "on" or "off")
			.. " (your setting). /proof role auto to follow your spec.")
	else
		self:Print(name .. " spec: Righteous Fury " .. (spec == "PROT" and "|cff33ff33on|r." or "|cffffd200off|r."))
	end
end

local function recheck(self)
	self:CheckSpec()
	-- Talent data can lag a moment behind the swap.
	C_Timer.After(1, function() self:CheckSpec() end)
	C_Timer.After(3, function() self:CheckSpec() end)
end

-- Which of these a client sends on a dual-spec swap varies; listening to all is harmless.
local function swapped(self)
	swappedAt = GetTime()
	recheck(self)
end
PP:On("ACTIVE_TALENT_GROUP_CHANGED", swapped)
PP:On("PLAYER_SPECIALIZATION_CHANGED", function(self, unit)
	if unit == nil or unit == "player" then swapped(self) end
end)
PP:On("ACTIVE_COMBAT_CONFIG_CHANGED", swapped)
PP:On("TRAIT_CONFIG_UPDATED", recheck)
PP:On("TRAIT_CONFIG_LIST_UPDATED", recheck)
PP:On("PLAYER_TALENT_UPDATE", recheck)
PP:On("CHARACTER_POINTS_CHANGED", function(self) self:CheckSpec() end)
PP:On("SPELLS_CHANGED", function(self) self:CheckSpec() end)
PP:On("PLAYER_ENTERING_WORLD", function(self) self:CheckSpec() end)
