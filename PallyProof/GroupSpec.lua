-- PallyProof: group members' specs. Shamans, druids and paladins want different blessings by
-- spec: Enhancement, Feral and Retribution hit things (Kings > Might > Wisdom); the other specs
-- cast (Kings > Wisdom > Might). Talents come from inspecting them (out of combat, one at a time,
-- the way the inspect window does it), from other PallyProof paladins, and until then from a
-- druid's form or the group role.

local _, ns = ...
local PP = ns.PP
local safe, flag, issecret = PP.safe, PP.flag, PP.issecret

PP.HYBRIDS = {
	SHAMAN = { trees = { "Elemental", "Enhancement", "Restoration" }, short = { "Ele", "Enh", "Resto" },
		kinds = { "caster", "melee", "caster" } },
	DRUID = { trees = { "Balance", "Feral", "Restoration" }, short = { "Balance", "Feral", "Resto" },
		kinds = { "caster", "melee", "caster" } },
	PALADIN = { trees = { "Holy", "Protection", "Retribution" }, short = { "Holy", "Prot", "Ret" },
		kinds = { "caster", "caster", "melee" } },
}

local INSPECT_CONFIG = (Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID) or -1
local INSPECT_GAP = 2     -- seconds between inspects (anyone's: yours, other addons')
local INSPECT_WAIT = 4    -- no answer by then (out of range): try again later
local RETRY_AFTER = 30
local FRESH_FOR = 600     -- look again after 10 minutes, in case they swapped specs
local PEER_FOR = 60       -- relayed observations have no timestamp
local SWAP_GRACE = 5     -- let in-flight inspections and old reports drain
local changedAt = {}

local talents = {}  -- talents[name] = { tree = 1-3 or nil, at = time, from = "inspect" | "self" | paladin's name, pts }
local failed = {}   -- failed[name] = time an inspect got no answer
local pending       -- { name, guid, at }
local lastNotify = -100
PP.memberTalents = talents

if type(hooksecurefunc) == "function" then
	pcall(hooksecurefunc, "NotifyInspect", function() lastNotify = GetTime() end)
end

function PP:SpecsOn() return not self.db or self.db.specs ~= false end

function PP:SetSpecs(on)
	self.db.specs = on and true or false
	if IsInGroup() then self:SendOwn(self:HelloString()) end
	self:Print(on and "spec blessings on: Enhancement, Feral and Retribution get Might before Wisdom, the other specs Wisdom before Might."
		or "spec blessings off: everyone gets their class's blessing.")
	self:MarkDirty()
end

---------------------------------------------------------------------------
-- What each shaman, druid and paladin in the group is
---------------------------------------------------------------------------
-- Their tree (1-3) and where it came from, or nil.
function PP:MemberTree(u)
	if u.name == self.player then
		local s = self.isPaladin and self:Spec()
		for i, key in ipairs(self.SPEC_TABS) do
			if key == s then return i, "your talents" end
		end
		return nil
	end
	local t = talents[u.name]
	if t and t.tree and (not t.relay or GetTime() - t.at < PEER_FOR) then return t.tree, t.from end
	return nil
end

local POWER_RAGE, POWER_ENERGY = 1, 3
local CASTER_FORMS = { "Moonkin Form", "Tree of Life" }
local formSeen = {} -- formSeen[name] = what a druid's last form said, for when they shift out

-- No talents known yet: a druid's form, the group role, then the druid's last form.
local function hint(self, u)
	local unit = u.unit
	if u.class == "DRUID" then
		local p = safe(UnitPowerType, unit)
		if p == POWER_ENERGY or p == POWER_RAGE then
			formSeen[u.name] = "melee"
			return "melee", (p == POWER_ENERGY) and "cat form" or "bear form"
		end
		local buffs = self:ReadAuras(unit, "HELPFUL")
		for _, f in ipairs(CASTER_FORMS) do
			if buffs[f] then
				formSeen[u.name] = "caster"
				return "caster", f
			end
		end
	end
	local role = safe(UnitGroupRolesAssigned, unit)
	if role == "HEALER" then return "caster", "healer role" end
	if role == "TANK" then return (u.class == "PALADIN") and "caster" or "melee", "tank role" end
	if role == "DAMAGER" and u.class == "PALADIN" then return "melee", "damage role" end
	if formSeen[u.name] then return formSeen[u.name], (formSeen[u.name] == "melee") and "cat/bear earlier" or "caster form earlier" end
	return nil
end

-- kinds[name] = { kind = "melee" | "caster", spec = tree name, short, from } for every
-- shaman, druid and paladin whose spec is known or guessed. Empty with specs turned off.
function PP:GroupKinds()
	local out = {}
	if not self:SpecsOn() then return out end
	for _, u in ipairs(self.roster) do
		local h = self.HYBRIDS[u.class]
		if h and u.name then
			local tree, from = self:MemberTree(u)
			if tree then
				out[u.name] = { kind = h.kinds[tree], spec = h.trees[tree], short = h.short[tree], from = from }
			else
				local kind, why = hint(self, u)
				if kind then out[u.name] = { kind = kind, from = why, short = why } end
			end
		end
	end
	return out
end

-- Whether a paladin's PallyProof hands out spec exceptions (1.5 or later, not turned off).
local function atLeast(v, major, minor)
	local a, b = tostring(v or ""):match("^(%d+)%.(%d+)")
	a, b = tonumber(a), tonumber(b)
	if not a then return false end
	return a > major or (a == major and b >= minor)
end

function PP:FollowsSpecs(name)
	if name == self.player then return self:SpecsOn() and not self.listenOnly end
	local info = self.pallys[name]
	return info ~= nil and info.addon == "PallyProof" and info.specs ~= false and atLeast(info.version, 1, 5)
end

---------------------------------------------------------------------------
-- Learning talents: inspecting, and other PallyProof paladins
---------------------------------------------------------------------------
function PP:LearnTree(name, tree, from, pts)
	local old = talents[name]
	local now = GetTime()
	local relay = from ~= "self" and from ~= "inspect"
	if relay and changedAt[name] and now - changedAt[name] < SWAP_GRACE then return end
	if old and old.tree and now - old.at < FRESH_FOR then
		if old.from == "self" and from == "inspect" and (not tree or now - old.at < SWAP_GRACE) then return end
		if relay and (not old.relay or now - old.at < PEER_FOR) then return end
	end
	talents[name] = { tree = tree, at = now, from = from, pts = pts, relay = relay }
	failed[name] = nil
	if from == "inspect" and tree and not (old and old.tree == tree) then
		self:SendOwn("SPEC " .. PP.Wire(name) .. " " .. tree)
	end
	self:MarkDirty()
end

-- "SPEC <name> <tree>": a PallyProof paladin's own spec, or one they inspected. 0 = unknown.
function PP:OnSpecMessage(sender, name, tree)
	if not name or name == self.player or type(tree) ~= "number" or tree < 0 or tree > 3 then return end
	local u = self.byName[name]
	if not u or not self.HYBRIDS[u.class] then return end
	if tree == 0 then
		if name == sender then self:LearnTree(name, nil, "self") end
		return
	end
	self:LearnTree(name, tree, (name == sender) and "self" or sender)
end

local function ownSpecMessage(self)
	local tree = self.isPaladin and self:MemberTree({ name = self.player })
	return "SPEC " .. PP.Wire(self.player) .. " " .. (tree or 0)
end

local sentOwn
function PP:ShareOwnSpec(force, target)
	if not self.isPaladin or not IsInGroup() then
		sentOwn = nil
		return
	end
	local msg = ownSpecMessage(self)
	if force or msg ~= sentOwn then
		sentOwn = msg
		self:SendOwn(msg, target)
	end
end

-- For a paladin who just joined: what you've inspected lately.
function PP:ShareKnownSpecs()
	local now = GetTime()
	for name, t in pairs(talents) do
		if t.from == "inspect" and t.tree and now - t.at < PEER_FOR and self.byName[name] then
			self:SendOwn("SPEC " .. PP.Wire(name) .. " " .. t.tree)
		end
	end
end

local function inspectable(self, u)
	local unit = u.unit
	if not flag(UnitIsConnected, false, unit) or not flag(UnitIsVisible, false, unit) then return false end
	if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret and flag(C_Secrets.ShouldUnitIdentityBeSecret, true, unit) then
		return false
	end
	return flag(CanInspect, false, unit, false)
end

-- One inspect at a time, out of combat, never while you have the inspect window open:
-- anyone not looked at yet first, then whoever was looked at longest ago.
function PP:InspectTick()
	local now = GetTime()
	if pending and now - pending.at > INSPECT_WAIT then
		if not pending.obsolete then failed[pending.name] = now end
		pending = nil
	end
	if pending or not self.isPaladin or not self:SpecsOn() or not IsInGroup() or InCombatLockdown() then return end
	if now - lastNotify < INSPECT_GAP or type(NotifyInspect) ~= "function" then return end
	local frame = _G.InspectFrame
	if frame and frame.IsShown and frame:IsShown() then return end
	local pick, pickAge
	for _, u in ipairs(self.roster) do
		if self.HYBRIDS[u.class] and u.name ~= self.player then
			local t = talents[u.name]
			local direct = t and (t.from == "inspect" or (t.from == "self" and t.tree))
			local age = direct and (now - t.at) or math.huge
			local f = failed[u.name]
			local refresh = t and t.from == "self" and 120 or FRESH_FOR
			if age >= refresh and not (f and now - f < RETRY_AFTER) and (not pick or age > pickAge) and inspectable(self, u) then
				pick, pickAge = u, age
			end
		end
	end
	if not pick then return end
	local guid = safe(UnitGUID, pick.unit)
	if type(guid) ~= "string" then return end
	pending = { name = pick.name, guid = guid, at = now }
	lastNotify = now
	if not pcall(NotifyInspect, pick.unit) then
		failed[pick.name] = now
		pending = nil
	end
end

-- Any inspect of a group member counts, yours or another addon's: read it while it's there.
PP:On("INSPECT_READY", function(self, guid)
	if type(guid) ~= "string" or issecret(guid) then return end
	if pending and pending.guid == guid then
		local obsolete = pending.obsolete
		pending = nil
		if obsolete then return end
	end
	local u
	for _, e in ipairs(self.roster) do
		if not e.isMe and self.HYBRIDS[e.class] and safe(UnitGUID, e.unit) == guid then u = e break end
	end
	if not u then return end
	if C_Traits and C_Traits.HasValidInspectData and not flag(C_Traits.HasValidInspectData, true) then
		failed[u.name] = GetTime()
		return
	end
	local pts = self:TraitTreePoints(INSPECT_CONFIG, self.HYBRIDS[u.class].trees)
	if not pts then
		failed[u.name] = GetTime()
		return
	end
	self.lastInspectRead = u.name .. " " .. table.concat(pts, "/")
	self:LearnTree(u.name, PP.LeadingTree(pts), "inspect", pts)
end)

-- After loading, refresh inspections in the background. A confirmed specialization
-- change invalidates even a previously self-reported tree and old form hints.
local function stale(name)
	local t = talents[name]
	if t and t.from ~= "self" then t.at = -1000 end
end
PP:On("PLAYER_SPECIALIZATION_CHANGED", function(self, unit)
	if type(unit) ~= "string" or unit == "player" then return end
	local name = self:NormalizeName(self:UnitFullName(unit))
	if not name or name == self.player then return end
	talents[name], failed[name], formSeen[name] = nil, nil, nil
	changedAt[name] = GetTime()
	-- Drain the old request without letting its reply restore the previous spec.
	if pending and pending.name == name then pending.obsolete = true end
	self:MarkDirty()
end)
PP:On("PLAYER_ENTERING_WORLD", function()
	for name in pairs(talents) do stale(name) end
end)
PP:On("GROUP_LEFT", function()
	wipe(talents)
	wipe(failed)
	wipe(formSeen)
	wipe(changedAt)
	pending, sentOwn = nil, nil
end)
PP:On("PLAYER_LOGIN", function(self)
	if not self.isPaladin then return end
	C_Timer.NewTicker(1, function()
		local ok, err = pcall(self.InspectTick, self)
		if not ok then geterrorhandler()(err) end
	end)
end)

---------------------------------------------------------------------------
-- /proof specs
---------------------------------------------------------------------------
local function ago(sec)
	if sec < 90 then return "just now" end
	return math.floor(sec / 60 + 0.5) .. " min ago"
end

local function orderText(self, kind)
	local list = (kind == "melee") and self.PRIORITY_MELEE or self.PRIORITY_MANA
	local out = {}
	for i = 1, 3 do out[i] = self.BLESSINGS[list[i]].label end
	return table.concat(out, " > ")
end

-- One line per shaman, druid and paladin: what they are, how PallyProof knows, what they get from you.
function PP:SpecLines()
	local lines = {}
	local kinds = self:GroupKinds()
	local plan = self:AutoPlan(kinds)
	local swaps = self:SpecSwaps(plan, kinds)
	local mine = swaps[self.player] or {}
	local now = GetTime()
	for _, u in ipairs(self.roster) do
		if self.HYBRIDS[u.class] then
			local k = kinds[u.name]
			local t = talents[u.name]
			local what
			if k and k.spec then
				local src = k.from
				if src == "inspect" then
					src = "inspected " .. ago(now - t.at)
				elseif src == "self" then
					src = "their PallyProof"
				elseif src ~= "your talents" then
					src = "from " .. src
				end
				what = k.spec .. " (" .. src .. ")"
			elseif k then
				what = k.from .. " (no talents seen yet)"
			elseif t and t.from == "inspect" and t.pts then
				what = "inspected, no tree leads (" .. table.concat(t.pts, "/") .. ")"
			elseif pending and pending.name == u.name then
				what = "inspecting..."
			elseif failed[u.name] then
				what = "not known (out of inspect range?)"
			else
				what = "not known yet"
			end
			local line = u.name .. ": " .. what
			if k then line = line .. " - " .. orderText(self, k.kind) end
			local b = mine[u.name]
			if b then line = line .. " |cff33ff33-> you give " .. self.BLESSINGS[b].label .. "|r" end
			lines[#lines + 1] = line
		end
	end
	return lines
end

function PP:PrintSpecs()
	if not self:SpecsOn() then
		return self:Print("spec blessings are off: everyone gets their class's blessing. /proof specs on to turn them back on.")
	end
	local lines = self:SpecLines()
	if #lines == 0 then return self:Print("no shamans, druids or paladins in your group.") end
	self:Print("specs (melee specs get Kings > Might > Wisdom):")
	for _, l in ipairs(lines) do self:Print("  " .. l) end
end

function PP:SpecDebugLine()
	local known, total = 0, 0
	for _, u in ipairs(self.roster) do
		if self.HYBRIDS[u.class] and u.name ~= self.player then
			total = total + 1
			if talents[u.name] and talents[u.name].tree then known = known + 1 end
		end
	end
	local api = (C_Traits and C_Traits.GetConfigInfo and "yes" or "no")
	return "Specs: " .. (self:SpecsOn() and "on" or "off") .. ", talents known for " .. known .. "/" .. total
		.. " (inspect=" .. (type(NotifyInspect) == "function" and "yes" or "no") .. " traits=" .. api
		.. " config=" .. tostring(INSPECT_CONFIG) .. (pending and (" waiting on " .. pending.name) or "")
		.. (self.lastInspectRead and (" last read: " .. self.lastInspectRead) or "") .. ")"
end
