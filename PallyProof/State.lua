-- PallyProof: what still needs doing before the pull, and the live Righteous Fury /
-- judgement lights in combat.

local _, ns = ...
local PP = ns.PP
local safe, flag = PP.safe, PP.flag

local RF_WARN = 10 * 60
local RF_REFRESH = 5 * 60
local BLESS_WARN, BLESS_LOW = 10 * 60, 5 * 60
local MEMORY_SECONDS = 3600
local CAST_GRACE = 2       -- a fresh cast is trusted this long before its buff shows up
local GREATER_SETTLE = 15  -- after a Greater Blessing, anyone it missed gets a normal one
local GREATER_LEVEL = 50   -- PallyPower only casts Greater Blessings on level 50+ targets

PP.state = { tasks = {}, aura = {}, rf = {}, bless = {}, seal = {}, judge = {} }

---------------------------------------------------------------------------
-- Role: decides Righteous Fury (and who auto-assign leaves out of judgement jobs).
-- Returns true = tanking, false = not tanking, nil = can't tell (leave RF alone),
-- and where the answer came from. On "auto" your spec decides (Protection = tank); the
-- group role only counts when the talents can't tell (no points yet, or a tie).
---------------------------------------------------------------------------
function PP:IsTank()
	local r = self.db.role
	if r == "tank" then return true, "set" end
	if r == "notank" then return false, "set" end
	if self.manualTank then return true, "manual" end
	local spec = self:Spec()
	if spec then return spec == "PROT", "spec" end
	local role = safe(UnitGroupRolesAssigned, "player")
	if role == "TANK" then return true, "group" end
	if role == "HEALER" or role == "DAMAGER" then return false, "group" end
	local me = self:GetMe()
	if me and me.raidRole == "MAINTANK" then return true, "maintank" end
	return nil
end

---------------------------------------------------------------------------
-- Blessings remembered from your own casts, for when the client hides
-- other players' buffs (battlegrounds, boss fights). Cleared on death.
---------------------------------------------------------------------------
local memory = {}   -- only one blessing from this caster per recipient

local function guidOf(unit)
	local g = safe(UnitGUID, unit)
	return g
end

local function rememberGUID(g, b, remaining)
	if not g then return end
	memory[g] = { blessing = b, expires = GetTime() + (remaining or MEMORY_SECONDS) }
end

function PP:Remember(unit, b, remaining)
	local entry = self.byUnit and self.byUnit[unit]
	if entry then self:InvalidateMember(entry) end
	rememberGUID(guidOf(unit), b, remaining)
end

-- A roster change can move a player between button press and cast success.
-- Skip hidden GUIDs instead of guessing who occupies a slot later.
function PP:CaptureRecipients(task)
	if not task.blessing then return end
	local recipients = {}
	for _, unit in ipairs(task.cover or { task.unit }) do
		local guid = guidOf(unit)
		if guid then recipients[#recipients + 1] = guid end
	end
	return recipients
end

local function forget(unit)
	local g = guidOf(unit)
	if g then memory[g] = nil end
end

PP:On("GROUP_LEFT", function() wipe(memory) end)

---------------------------------------------------------------------------
-- Your own Righteous Fury and seal. Forever leaves both out of the aura list in
-- combat, so the last reading and your own casts carry them through a fight.
-- The seal is only watched (and tells the judgement timer which judgement you cast): it is
-- never assigned and never part of pre-pull prep.
---------------------------------------------------------------------------
local selfMem = {}                     -- rf = { exp, cast }, seal = { key, exp, cast }
local selfDur = { rf = 1800, seal = 30 }

-- buffs/hidden from ReadAuras("player"). fighting = in combat (a missing buff proves nothing).
function PP:ReadSelf(buffs, hidden, fighting)
	local now = GetTime()
	local trustMissing = not hidden and not fighting
	local rfName = self:RFName()
	local rf = rfName and buffs[rfName]
	if rf then
		if rf.duration and rf.duration > 60 and rf.duration < 36000 then selfDur.rf = rf.duration end
		-- A hidden timer must not restart an expired countdown. Only a cast or
		-- a readable expiry can extend a timer we already have.
		if rf.remaining < PP.HUGE then
			selfMem.rf = { exp = now + rf.remaining }
		elseif not selfMem.rf then
			selfMem.rf = { exp = now + selfDur.rf }
		end
	elseif trustMissing and not (selfMem.rf and selfMem.rf.cast and now - selfMem.rf.cast < CAST_GRACE) then
		selfMem.rf = nil
	end
	local key, remaining, dur = self:ActiveSeal(buffs, self:JudgeSeal())
	if key then
		if dur and dur > 5 and dur < 600 then selfDur.seal = dur end
		-- Keep even an expired timer when the same seal's expiry is hidden.
		-- A recognized seal cast updates selfMem directly in OnPlayerCast.
		if remaining < PP.HUGE then
			selfMem.seal = { key = key, exp = now + remaining }
		elseif not selfMem.seal or selfMem.seal.key ~= key then
			selfMem.seal = { key = key, exp = now + selfDur.seal }
		end
		self.lastSeal = key
	elseif trustMissing and not (selfMem.seal and selfMem.seal.cast and now - selfMem.seal.cast < CAST_GRACE) then
		selfMem.seal = nil
	end
	local view = { estimated = (hidden or fighting) and true or false }
	if selfMem.rf and selfMem.rf.exp > now then view.rfLeft = selfMem.rf.exp - now end
	if selfMem.seal and selfMem.seal.exp > now then
		view.sealKey, view.sealLeft = selfMem.seal.key, selfMem.seal.exp - now
	end
	return view
end

function PP:CurrentSeal()
	local s = selfMem.seal
	if s and s.exp > GetTime() then return s.key end
	return nil
end

---------------------------------------------------------------------------
-- Out-of-combat evaluation
---------------------------------------------------------------------------
local function newTask(kind, label, icon, fields)
	local t = fields or {}
	t.kind, t.label, t.icon = kind, label, icon
	return t
end

function PP:EvaluateAura(tasks, buffs)
	local st = self.state.aura
	wipe(st)
	local want = self:MyAura()
	local active = self:ActiveAura(buffs)
	st.active = active
	if want > 0 and self:KnowsAura(want) then
		st.want = want
		if active == want then
			st.status = "ok"
		else
			st.status = "need"
			tasks[#tasks + 1] = newTask("aura", self.AURAS[want].label .. " Aura", self:IconOf(self.AURAS[want].id, self.AURAS[want].icon),
				{ spell = self:AuraName(want), unit = "player" })
		end
	elseif want > 0 then
		st.status, st.unavailable = "warn", true
	elseif active then
		st.status = "ok"
	elseif self:KnowsAura(1) then
		-- No aura assigned and none running: Devotion beats nothing.
		st.status = "need"
		st.want = 1
		tasks[#tasks + 1] = newTask("aura", "Devotion Aura (none assigned)", self:IconOf(self.AURAS[1].id, self.AURAS[1].icon),
			{ spell = self:AuraName(1), unit = "player" })
	else
		st.status = "na"
	end
end

function PP:EvaluateRF(tasks, view, inCombat)
	local st = self.state.rf
	wipe(st)
	local name = self:RFName()
	local tank, source = self:IsTank()
	local left = view.rfLeft
	st.tank, st.source, st.active, st.remaining, st.estimated = tank, source, left ~= nil, left, view.estimated
	if not name or not self:KnowsName(name) then
		st.status = "na"
	elseif tank == true then
		if left and left > RF_WARN then
			st.status = "ok"
		elseif left and left > RF_REFRESH then
			st.status = "soon"
		else
			-- An unidentified cast is not evidence that Fury was refreshed.
			st.status = left and left > 0 and "low" or "need"
			if not inCombat then
				tasks[#tasks + 1] = newTask("rf", "Righteous Fury", self:IconOf(self.RF_ID, self.RF_ICON), { spell = name, unit = "player" })
			end
		end
	elseif tank == false and left then
		st.off = true
		st.status = inCombat and "warn" or "need"
		if not inCombat then
			tasks[#tasks + 1] = newTask("cancel", "Cancel Righteous Fury (you're not tanking)", self:IconOf(self.RF_ID, self.RF_ICON),
				{ macrotext = "/cancelaura " .. name })
		end
	elseif tank == false then
		st.status = "ok"
	else
		st.status = left and "ok" or "na" -- role unknown: leave it be
	end
end

-- HUGE means unreadable for blessings. Never let it outrank a real expiry.
local function timed(a)
	return a and a.remaining < PP.HUGE and a.remaining or nil
end

local function longest(a, g)
	local x, y = timed(a), timed(g)
	return x and y and math.max(x, y) or x or y
end

-- One group member's state for a blessing.
local function memberState(self, u, b, threshold, reuse, now, combat)
	local unit = u.unit
	local rec = { u = u, unit = unit, b = b }
	local cached = u.blessingRead
	if reuse and cached and cached.b == b and now - cached.at < 2 then
		rec.level = cached.level
		rec.remaining = cached.expires and cached.expires - now
		rec.status = (rec.remaining and rec.remaining > threshold) and "ok" or "need"
		return rec
	end
	if not flag(UnitIsConnected, true, unit) then
		u.blessingRead = nil
		rec.status = "offline"
		return rec
	end
	if flag(UnitIsDeadOrGhost, false, unit) then
		u.blessingRead = nil
		u.blessingTimer = nil
		forget(unit)
		rec.status = "dead"
		return rec
	end
	local level = safe(UnitLevel, unit)
	rec.level = (level and level > 0) and level or 60
	local buffs, hidden = self:ReadAuras(unit, "HELPFUL")
	local name, gname = self:BlessName(b), self:GreaterName(b)
	local normal, greater = name and buffs[name], gname and buffs[gname]
	local remaining = longest(normal, greater)
	local own = longest(normal and normal.own, greater and greater.own)
	if own and (not remaining or own > remaining) then remaining = own end
	local guid = guidOf(unit)
	local have = normal or greater
	if own then
		rememberGUID(guid, b, own)
	elseif not hidden and not combat and (not have or
			(not normal or normal.mine == false) and (not greater or greater.mine == false)) then
		if guid and memory[guid] and memory[guid].blessing == b then memory[guid] = nil end
	end
	-- Keep observed coverage separate from our own casts. A combat restriction
	-- can hide the entire aura, its timer, or the recipient's GUID.
	local lastCast = guid and memory[guid]
	if remaining then
		u.blessingTimer = { b = b, guid = guid, expires = now + remaining, lastCast = lastCast }
	elseif have or hidden or combat then
		local timer = u.blessingTimer
		-- Prefer a measured timer over an older cast estimate, even after
		-- expiry. A newly confirmed cast replaces the memory entry.
		if (have or combat) and timer and timer.b == b and
				(not guid or (timer.guid == guid and timer.lastCast == lastCast)) then
			remaining = math.max(0, timer.expires - now)
		elseif lastCast and lastCast.blessing == b then
			remaining = math.max(0, lastCast.expires - now)
		end
	else
		u.blessingTimer = nil
	end
	rec.remaining = remaining
	u.blessingRead = { b = b, level = rec.level, at = now, expires = remaining and now + remaining }
	rec.status = (remaining and remaining > threshold) and "ok" or "need"
	return rec
end

local greaterCastAt = {} -- greaterCastAt[classID] = time of your last Greater Blessing on that class

local function sortTasks(list)
	table.sort(list, function(x, y)
		if x.remaining ~= y.remaining then return x.remaining < y.remaining end
		return x.target < y.target
	end)
end

-- A line in chat the first time you switch someone to their spec's blessing.
local announced = {}
function PP:AnnounceSwaps()
	local mine = (self.swaps and self.swaps[self.player]) or {}
	for name, b in pairs(mine) do
		if announced[name] ~= b then
			announced[name] = b
			local u, k = self.byName[name], self.kinds[name]
			local classB = u and u.classID and (self:ClassBlessing(self.player, u.classID)) or 0
			local who = (name == self.player) and "You're " or (name .. " is ")
			local what = (k and (k.spec or k.from)) or "a different spec"
			self:Print(who .. what .. ": Blessing of " .. self.BLESSINGS[b].label
				.. ((classB > 0 and self.BLESSINGS[classB]) and (" instead of " .. self.BLESSINGS[classB].label) or "") .. ".")
		end
	end
	for name in pairs(announced) do
		if not mine[name] then announced[name] = nil end
	end
end

-- Class-wide casts couple members of one class. Reuse the other classes'
-- tasks and counters until the plan changes or the periodic full check.
local function evaluateClass(self, members, threshold, useGreater, reuse, now, combat)
	local st = { total = 0, away = 0, ok = 0, tooLow = 0, awayNames = {}, unknown = {} }
	local function away(rec, suffix)
		st.away = st.away + 1
		st.awayNames[#st.awayNames + 1] = rec.u.name .. (suffix or "")
	end

	local singles, groups = {}, {}
	for _, u in ipairs(members) do
		local b, source = self:MyBlessingFor(u)
		local d = b and b > 0 and self.BLESSINGS[b]
		if b and b > 0 and not d then
			st.unknown["#" .. b] = true
		elseif d and not self:KnowsBlessing(b) then
			st.unknown[d.label] = true -- assigned something you can't cast
		elseif d then
			local rec = memberState(self, u, b, threshold, reuse, now, combat)
			rec.source = source
			if rec.status ~= "offline" then st.total = st.total + 1 end
			if rec.status == "dead" then
				away(rec, " (dead)")
			elseif rec.status == "ok" or rec.status == "need" then
				local expires = now + (rec.remaining or 0)
				st.expires = math.min(st.expires or expires, expires)
				if rec.status == "ok" then
					st.nextExpiry = math.min(st.nextExpiry or expires, expires)
					if combat then st.ok = st.ok + 1 end
				end
			end
			if not combat and (rec.status == "ok" or rec.status == "need") then
				-- A class blessing goes out as one Greater Blessing for the whole class. Personal and
				-- spec exceptions, low levels and anyone a recent Greater missed get a normal one.
				local c = u.classID
				local exception = (source == "personal" or source == "spec")
				local classB = exception and (self:ClassBlessing(self.player, c)) or b
				local gcast, gid, gmin
				if useGreater and classB == b then gcast, gid, gmin = self:GreaterCastFor(b) end
				local settled = greaterCastAt[c] and now - greaterCastAt[c] < GREATER_SETTLE
				if gcast and rec.level >= math.max(gmin or 0, GREATER_LEVEL) and not settled then
					local g = groups[c]
					if not g then
						g = { b = b, cast = gcast, id = gid, members = {} }
						groups[c] = g
					end
					table.insert(g.members, rec)
				elseif rec.status == "ok" then
					st.ok = st.ok + 1
				else
					singles[#singles + 1] = rec
				end
			end
		end
	end

	-- Greater Blessings: one cast per class that has anyone running low.
	local greaterTasks = {}
	for c, g in pairs(groups) do
		local needers, soonest = {}, nil
		for _, rec in ipairs(g.members) do
			if rec.status == "need" then
				needers[#needers + 1] = rec
				local r = rec.remaining or 0
				if not soonest or r < soonest then soonest = r end
			else
				st.ok = st.ok + 1
			end
		end
		if #needers > 0 then
			-- Cast it on someone in range, preferably someone who needs it.
			local target, cover = nil, {}
			local spell = g.id or g.cast
			local function reachable(rec)
				return flag(UnitIsVisible, true, rec.unit) and self:InRange(spell, rec.unit) ~= false
			end
			for _, rec in ipairs(needers) do
				if reachable(rec) then
					cover[#cover + 1] = rec.unit
					target = target or rec
				else
					away(rec)
				end
			end
			if not target then
				for _, rec in ipairs(g.members) do
					if rec.status == "ok" and reachable(rec) then target = rec break end
				end
			end
			if target and #cover > 0 then
				local d = self.BLESSINGS[g.b]
				greaterTasks[#greaterTasks + 1] = newTask("bless",
					"Greater " .. d.label .. " -> " .. self.CLASS_SHORT[c] .. " (" .. #needers .. ")",
					self:IconOf(d.greater, d.icon),
					{ spell = g.cast, baseName = self:GreaterName(g.b), unit = target.unit, target = target.u.name,
						blessing = g.b, remaining = soonest or 0, greaterClass = c, cover = cover, greater = true })
			end
		end
	end

	-- Normal blessings
	local list = {}
	for _, rec in ipairs(singles) do
		local cast, castID = self:BlessingCastFor(rec.b, rec.unit)
		if not cast then
			st.tooLow = st.tooLow + 1
		elseif not flag(UnitIsVisible, true, rec.unit) or self:InRange(castID, rec.unit) == false then
			away(rec)
		else
			local d = self.BLESSINGS[rec.b]
			local k = rec.source == "spec" and self.kinds[rec.u.name]
			local tag = k and k.short and (" (" .. k.short .. ")") or ""
			list[#list + 1] = newTask("bless", d.label .. " -> " .. rec.u.name .. tag, self:IconOf(d.id, d.icon),
				{ spell = cast, baseName = self:BlessName(rec.b), unit = rec.unit, target = rec.u.name, blessing = rec.b,
					remaining = rec.remaining or 0 })
		end
	end
	st.greaterTasks, st.list = greaterTasks, list
	return st
end

function PP:EvaluateBlessings(tasks, reuse, combat)
	local st = self.state.bless
	wipe(st)
	st.need, st.away, st.ok, st.total, st.tooLow = 0, 0, 0, 0, 0
	st.awayNames = {}
	st.unknown = {}
	local threshold = (self.db.threshold or 10) * 60
	local useGreater, why = self:UseGreater()
	st.greater, st.greaterWhy = useGreater, why
	if not combat and why == "nosymbols" and not self.warnedSymbols then
		self.warnedSymbols = true
		self:Print("|cffffd200out of Symbols of Kings|r: casting normal blessings until you restock.")
	elseif not combat and why ~= "nosymbols" then
		self.warnedSymbols = nil
	end
	local now = GetTime()
	if not combat or not self.plan then self:GroupPlan(not reuse) end
	if not combat then self:AnnounceSwaps() end

	local cache = self.blessingClasses
	if not reuse or not cache or cache.plan ~= self.plan or cache.greater ~= useGreater or cache.combat ~= combat
			or cache.threshold ~= threshold or now >= cache.untilTime then
		cache = { plan = self.plan, greater = useGreater, combat = combat, threshold = threshold, untilTime = now + 2, classes = {} }
		for _, u in ipairs(self.roster) do
			local c = u.classID or 0
			local group = cache.classes[c] or { members = {} }
			cache.classes[c] = group
			group.members[#group.members + 1] = u
		end
		self.blessingClasses = cache
	end
	local greaterTasks, list = {}, {}
	for _, group in pairs(cache.classes) do
		local result = group.result
		-- A timer can cross the refresh threshold between aura events.
		if not result or (result.nextExpiry and result.nextExpiry - now <= threshold) then
			result = evaluateClass(self, group.members, threshold, useGreater, reuse, now, combat)
			group.result = result
		end
		if result.expires then
			st.expires = math.min(st.expires or result.expires, result.expires)
		end
		st.total, st.ok = st.total + result.total, st.ok + result.ok
		st.away, st.tooLow = st.away + result.away, st.tooLow + result.tooLow
		for label in pairs(result.unknown) do st.unknown[label] = true end
		for _, name in ipairs(result.awayNames) do st.awayNames[#st.awayNames + 1] = name end
		for _, task in ipairs(result.greaterTasks) do greaterTasks[#greaterTasks + 1] = task end
		for _, task in ipairs(result.list) do list[#list + 1] = task end
	end
	-- Greater Blessings first (they would overwrite a personal one cast before them), then
	-- normal ones; missing buffs first, then whoever runs out soonest.
	sortTasks(greaterTasks)
	sortTasks(list)
	for _, t in ipairs(greaterTasks) do tasks[#tasks + 1] = t end
	for _, t in ipairs(list) do tasks[#tasks + 1] = t end
	st.need = #greaterTasks + #list

	if next(st.unknown) then
		local names = {}
		for label in pairs(st.unknown) do names[#names + 1] = label end
		table.sort(names)
		st.unknownText = table.concat(names, ", ")
		if not combat and st.unknownText ~= self.warnedUnknown then
			self.warnedUnknown = st.unknownText
			self:Print("|cffff3333you're assigned Blessing of " .. st.unknownText .. " but don't know it.|r Tell your leader, or /proof to change it.")
		end
	end
	st.remaining = st.expires and math.max(0, st.expires - now)
	if st.remaining == 0 then
		st.status = "need"
	elseif st.remaining and st.remaining <= BLESS_LOW then
		st.status = "low"
	elseif st.remaining and st.remaining <= BLESS_WARN then
		st.status = "soon"
	elseif st.tooLow > 0 then
		st.status = "warn"
	elseif st.total == 0 then
		st.status = next(st.unknown) and "warn" or "na"
	elseif st.away > 0 or next(st.unknown) then
		st.status = "warn"
	else
		st.status = "ok"
	end
end

-- Full scans and countdown ticks use the same thresholds. An unidentified
-- cast cannot confirm a refresh or suppress the missing-seal warning.
local function sealStatus(left, inCombat)
	if not left or left <= 0 then return inCombat and "need" or "na" end
	if left < 5 then return "low" end
	if left <= 10 then return "soon" end
	return "ok"
end

function PP:EvaluateSeal(view, inCombat)
	local st = self.state.seal
	wipe(st)
	st.active, st.remaining, st.estimated, st.last = view.sealKey, view.sealLeft, view.estimated, self.lastSeal
	st.inCombat = inCombat
	st.exp = view.sealLeft and (GetTime() + view.sealLeft) or nil
	st.status = sealStatus(st.remaining, inCombat)
end

-- Keeps the seal countdown moving between full scans. True when the light changed.
function PP:SealTick(now)
	local st = self.state.seal
	if not st.exp or not st.active then return false end
	local left = st.exp - now
	local before, previousLeft = st.status, st.remaining
	st.status = sealStatus(left, st.inCombat)
	if left <= 0 then
		st.active, st.remaining, st.exp = nil, nil, nil
		self:MarkDirty()
	else
		st.remaining = left
	end
	return not st.active or st.status ~= before or math.ceil(left) ~= math.ceil(previousLeft)
end

-- The seal your judgement job uses (nil without a job).
function PP:JudgeSeal()
	local d = self.JUDGEMENTS[self:MyJudge()]
	return d and d.seal
end

---------------------------------------------------------------------------
-- Your casts: Righteous Fury, seals and judgements (for the timer), and what the key just cast.
---------------------------------------------------------------------------
-- Your judgements by target GUID: { t, guid, role (judgement key or nil), seal }. lastJudge is
-- the newest, for when the client hides a GUID. Forgotten when combat ends.
local judgeCasts, lastJudge = {}, nil
local JUDGE_FORGET = 600

function PP:OnPlayerCast(spellID)
	local now = GetTime()
	if spellID == nil or PP.issecret(spellID) then
		self.blindCast = now -- the client hid what you cast
		self:MarkDirty()
		return
	end
	local name = self:SpellInfo(spellID)
	if spellID == self.JUDGEMENT_ID or (name and name == self:NameOf(self.JUDGEMENT_ID)) then
		if not self:JudgeSeal() then return self:MarkDirty() end
		local seal = self:CurrentSeal() or self.lastSeal
		local sealRole
		for r, d in ipairs(self.JUDGEMENTS) do
			if d.seal == seal then sealRole = r end
		end
		local g = guidOf("target")
		lastJudge = { t = now, guid = g, role = sealRole, seal = seal }
		for k, c in pairs(judgeCasts) do
			if now - c.t > JUDGE_FORGET then judgeCasts[k] = nil end
		end
		if g then judgeCasts[g] = lastJudge end
	elseif name and name == self:RFName() then
		selfMem.rf = { exp = now + selfDur.rf, cast = now }
		-- The key never puts Righteous Fury on a non-tank, so this was you. Go with it.
		if self:IsTank() == false then
			if self.db.role == "auto" then
				self.manualTank = true
				self:Print("you put Righteous Fury on, so you count as the tank until you leave the group or swap specs. Not tanking? /proof notank")
			else
				self:Print("you're set to |cffffd200not tanking|r, so the key will take Righteous Fury off again. Tanking? /proof tank")
			end
		end
	elseif name then
		for key in pairs(self.SEALS) do
			if name == self:SealName(key) then
				selfMem.seal = { key = key, exp = now + selfDur.seal, cast = now }
				self.lastSeal = key
				self.sealCastAt = now -- the echo counter ignores the buff change this causes
			end
		end
	end
	local p = self.pending
	if p and now - p.at < 3 and name and p.spellName and name == p.spellName then
		if p.greaterClass then greaterCastAt[p.greaterClass] = now end
		if p.blessing then
			for _, guid in ipairs(p.recipients or {}) do rememberGUID(guid, p.blessing) end
			self:InvalidateBlessings()
		end
		self.pending = nil
	end
	self:MarkDirty()
end

-- The key just took Righteous Fury off.
function PP:OnCancelRF() selfMem.rf = nil end

---------------------------------------------------------------------------
-- Judgement light.
--   With a job: role reminder out of combat; in combat red until you've judged your target
--   with it, then a timer.
--   Without a job: stay grey and skip target checks.
-- Forever hides target debuffs in combat, so the timer then runs from your own casts.
---------------------------------------------------------------------------
local function judgeWarn(d) return math.min(8, d.duration / 4) end

-- Your judgement on this target, if any.
local function castOn(g)
	if g and judgeCasts[g] then return judgeCasts[g] end
	if lastJudge and (g == nil or lastJudge.guid == nil) then return lastJudge end
	return nil
end

-- Time left on judgement r: green, yellow near the end, red ("faded") when gone.
function PP:JudgeTimer(st, r, left, estimated)
	local d = self.JUDGEMENTS[r]
	st.estimated = estimated or nil
	if left == nil or left >= PP.HUGE then
		st.active, st.status = r, "ok"
	elseif left > 0 then
		st.active, st.remaining = r, left
		st.status = left <= judgeWarn(d) and "soon" or "ok"
	else
		st.faded, st.status = r, "need"
	end
end

function PP:EvaluateJudge()
	local st = self.state.judge
	wipe(st)
	local role = self:MyJudge()
	if not self.JUDGEMENTS[role] then st.status = "na"; return end
	st.role = role
	local inCombat = InCombatLockdown()
	if not inCombat then
		st.status = "ok" -- you have a job; nothing to time before the pull
		return
	end
	local hostile = flag(UnitCanAttack, false, "player", "target") and not flag(UnitIsDeadOrGhost, false, "target")
	if not hostile then
		st.status = "idle"
		return
	end
	local debuffs, hidden, readable = self:ReadAuras("target", "HARMFUL")
	local trusted = not hidden and readable > 0 -- in combat an empty list proves nothing

	-- 1. What the game shows, when it shows anything.
	local info = debuffs[self:JudgeDebuffName(role) or ""]
	if info then return self:JudgeTimer(st, role, info.remaining) end

	-- 2. Your own casts.
	local c = castOn(guidOf("target"))
	local now = GetTime()
	if c then
		local r = c.role or (c.seal == nil and role or nil)
		if r ~= role then
			st.other = r
		else
			if trusted then
				-- The game can see the target's debuffs and yours isn't there.
				st.faded, st.status = r, "need"
				return
			end
			return self:JudgeTimer(st, r, self.JUDGEMENTS[r].duration - (now - c.t), true)
		end
	end
	if trusted then
		st.status = "need"
		return
	end
	-- A hidden cast may already have applied the assigned judgement.
	local blind = self.blindCast and self.combatStart and self.blindCast >= self.combatStart
	if blind then
		st.status = "unknown"
	else
		st.status = "need"
	end
end

---------------------------------------------------------------------------
function PP:Evaluate(reuse)
	if not self.isPaladin or not self.db then return end
	local lockdown = InCombatLockdown()
	local fighting = lockdown or flag(UnitAffectingCombat, false, "player")
	self.state.inCombat = lockdown
	local buffs, hidden = self:ReadAuras("player", "HELPFUL")
	local restricted = self:AurasRestricted() or hidden or lockdown or false
	if self.lastRestricted ~= restricted then
		self.lastRestricted = restricted
		self:InvalidateBlessings()
	end
	local view = self:ReadSelf(buffs, hidden, fighting)
	self:EvaluateJudge()
	if self.EvaluateEcho then self:EvaluateEcho() end
	if lockdown then
		-- Keep timers live without preparing casts during lockdown.
		self.state.tasks, self.state.ready, self.state.blocked = {}, false, nil
		self:EvaluateRF({}, view, true)
		self:EvaluateSeal(view, true)
		self:EvaluateBlessings(self.state.tasks, reuse, true)
		return
	end
	local tasks = {}
	-- Order matters: aura, Righteous Fury, then blessings.
	self:EvaluateAura(tasks, buffs)
	self:EvaluateRF(tasks, view, false)
	self:EvaluateBlessings(tasks, reuse)
	self:EvaluateSeal(view, false) -- watched only: never a task
	self.state.tasks = tasks
	local b, reasons = self.state.bless, {}
	if self.state.aura.unavailable then reasons[#reasons + 1] = "assigned aura unavailable" end
	if b.unknownText then reasons[#reasons + 1] = "unlearned blessing: " .. b.unknownText end
	if b.tooLow > 0 then reasons[#reasons + 1] = b.tooLow .. " too low level" end
	if b.away > 0 then reasons[#reasons + 1] = b.away .. " out of range or dead" end
	self.state.blocked = #reasons > 0 and table.concat(reasons, ", ") or nil
	self.state.ready = #tasks == 0 and not self.state.blocked
end

PP:On("UNIT_SPELLCAST_SUCCEEDED", function(self, unit, _, spellID)
	if unit == "player" then self:OnPlayerCast(spellID) end
end, "player")

PP:On("PLAYER_REGEN_DISABLED", function(self) self.combatStart = GetTime() end)
PP:On("PLAYER_REGEN_ENABLED", function(self) wipe(judgeCasts); lastJudge = nil end)
PP:On("PLAYER_DEAD", function(self) wipe(selfMem) end)
PP:On("PLAYER_ENTERING_WORLD", function() wipe(memory) end)

---------------------------------------------------------------------------
-- /proof debug: what the addon can see, for bug reports.
---------------------------------------------------------------------------
local function fmt(v)
	if v == nil then return "-" end
	if type(v) == "number" then
		if v >= PP.HUGE then return "permanent" end
		return string.format("%.0f", v)
	end
	return tostring(v)
end

function PP:DebugReport()
	local out = function(s) self:Print("|cff999999debug|r " .. s) end
	local buffs, hidden, readable = self:ReadAuras("player", "HELPFUL")
	local fighting = InCombatLockdown() or flag(UnitAffectingCombat, false, "player")
	out("combat=" .. fmt(InCombatLockdown()) .. " fighting=" .. fmt(fighting) .. " restricted=" .. fmt(self:AurasRestricted())
		.. " your buffs readable=" .. fmt(readable) .. " hidden=" .. fmt(hidden))
	local tank, source = self:IsTank()
	local pts = self:TalentPoints()
	local has = function(t, k) return (t and t[k]) and "yes" or "no" end
	out("spec=" .. fmt(self:SpecName()) .. " points=" .. (pts and table.concat(pts, "/") or "-") .. " from=" .. fmt(self.talentSource)
		.. (self.talentNames and (" trees=" .. table.concat(self.talentNames, ",")) or "")
		.. " (trait API=" .. has(C_ClassTalents, "GetActiveConfigID") .. "/" .. has(C_Traits, "GetGroupCurrencyInfo")
		.. ", old tabs API=" .. has(_G, "GetNumTalentTabs") .. ") talent group=" .. fmt(self:TalentGroup()))
	out("role setting=" .. fmt(self.db.role) .. " group role=" .. fmt(safe(UnitGroupRolesAssigned, "player"))
		.. " tanking=" .. fmt(tank) .. " (from " .. fmt(source) .. ")")
	local rfName = self:RFName()
	local rf = rfName and buffs[rfName]
	out("Righteous Fury: name=" .. fmt(rfName) .. " known=" .. fmt(rfName and self:KnowsName(rfName))
		.. " seen=" .. fmt(rf ~= nil) .. " left=" .. fmt(rf and rf.remaining) .. " remembered left="
		.. fmt(selfMem.rf and selfMem.rf.exp - GetTime()))
	local key, left = self:ActiveSeal(buffs, self:JudgeSeal())
	out("Seal (for the judgement timer): seen=" .. fmt(key) .. " left=" .. fmt(left) .. " remembered="
		.. fmt(selfMem.seal and selfMem.seal.key) .. " judgement=" .. fmt(self:MyJudge()))
	local js = self.state.judge or {}
	local jc = castOn(guidOf("target"))
	out("Judgement light: " .. fmt(js.status) .. " job=" .. fmt(self:MyJudge()) .. " showing=" .. fmt(js.active or js.faded)
		.. " left=" .. fmt(js.remaining) .. " estimated=" .. fmt(js.estimated) .. "; your last on this target: "
		.. (jc and (fmt(jc.role) .. " with seal " .. fmt(jc.seal) .. ", " .. fmt(GetTime() - jc.t) .. "s ago") or "none"))
	if self.EchoDebugLine then out(self:EchoDebugLine()) end
	local gtext = self:GreaterText()
	out("Greater: setting=" .. fmt(self:GreaterSetting()) .. " -> " .. gtext .. "; Reagent Economy=" .. fmt(self:HasReagentEconomy())
		.. " symbols=" .. fmt(self:SymbolCount()) .. " known=" .. fmt(self:KnowsAnyGreater()))
	if self.SpecDebugLine then out(self:SpecDebugLine()) end
	local names = {}
	for n, info in pairs(buffs) do names[#names + 1] = n .. "(" .. fmt(info.remaining) .. ")" end
	table.sort(names)
	out("your buffs: " .. (#names > 0 and table.concat(names, ", ") or "none readable"))
end
