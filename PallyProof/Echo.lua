-- PallyProof: Unsealed Wrath echo counter (Retribution).
-- Each melee hit stores an Echo of your seal, up to 3, for 15 s. A hit with a different seal
-- releases them all. Only prompt for a switch at 3.
-- Forever hides your buffs from addons in combat, so there the count follows your swings.
-- A swing only counts when your buffs change with it: a miss stores nothing and changes nothing.
-- Your own seal casts change your buffs too, so those changes don't count as a hit; a swing
-- right at a seal switch can't be told apart and counts as a hit.

local _, ns = ...
local PP = ns.PP
local issecret = PP.issecret

local MAX, DURATION = PP.ECHO_MAX, PP.ECHO_DURATION
local PAIR = 0.2       -- a swing and the buff change it causes arrive this close together
local SEAL_OWN = 0.1   -- a buff change this soon after your seal cast is the seal itself
local SEAL_NEAR = 0.25 -- a swing this close to a seal switch counts as a hit (can't tell)
local UNPAIRED_MAX = 6 -- this many swings in a row with no buff change: stop telling misses apart

local echo = { n = 0 } -- seal = seal key, n = stacks, exp = expiry, exact = read from the game
local seenEcho = false -- an Echo buff has shown up this session
local lastAuraAt, pendingSwing = -100, nil
local swingsPair = false -- buff changes have been seen arriving with swings
local unpaired = 0

PP.state.echo = {}

function PP:HasUnsealedWrath()
	local id = self.UNSEALED_WRATH_ID
	if self:IsKnown(id) or PP.flag(_G.IsPlayerSpell, false, id) then return true end
	local name = self:NameOf(id)
	return name ~= nil and self:KnowsName(name)
end

-- Retribution with Unsealed Wrath (or once its Echoes have shown up).
function PP:EchoOn()
	if not self.isPaladin then return false end
	local spec = self:Spec()
	if spec ~= nil and spec ~= "RET" then return false end
	return self:HasUnsealedWrath() or seenEcho
end

---------------------------------------------------------------------------
-- What the game shows
---------------------------------------------------------------------------
-- One Echo buff by spell ID: "none", "seen" (there, details hidden), the aura, or nil (no answer).
local function readEcho(id)
	local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
	if not get then return nil end
	local ok, a = pcall(get, id)
	if not ok then return nil end
	if issecret(a) then return "seen" end
	if a == nil then return "none" end
	if type(a) ~= "table" then return nil end
	return a
end

-- Out of combat the game shows everything; in combat usually nothing, though an Echo that does
-- show still proves it's there.
function PP:SyncEchoes(now)
	local trustNone = not self:AurasRestricted() and not InCombatLockdown()
	local allNone = true
	for key, id in pairs(self.ECHOES) do
		local a = readEcho(id)
		if a ~= "none" then allNone = false end
		if a ~= nil and a ~= "none" then
			seenEcho = true
			local n = type(a) == "table" and a.applications or nil
			local exp = type(a) == "table" and a.expirationTime or nil
			if issecret(n) or type(n) ~= "number" then n = nil end
			if issecret(exp) or type(exp) ~= "number" or exp <= 0 then exp = nil end
			if n then
				echo.seal, echo.n, echo.exp, echo.exact = key, math.max(1, math.min(MAX, n)), exp or (now + DURATION), true
			elseif echo.n == 0 or echo.seal ~= key then
				echo.seal, echo.n, echo.exp, echo.exact = key, 1, exp or (now + DURATION), false
			end
			return
		end
	end
	if allNone and trustNone and echo.n > 0 then
		echo.n, echo.seal, echo.exp, echo.exact = 0, nil, nil, true
	end
end

---------------------------------------------------------------------------
-- Swings
---------------------------------------------------------------------------
-- A swing that hit: stores an Echo of your seal, or releases the ones of another seal.
local function landed(self, now)
	if echo.n > 0 and (echo.exp or 0) <= now then echo.n, echo.seal, echo.exp = 0, nil, nil end
	local seal = self:CurrentSeal()
	if not seal then return end -- no seal, nothing to copy
	if echo.n > 0 and echo.seal ~= seal then
		echo.n, echo.seal, echo.exp = 0, nil, nil
	elseif self.ECHOES[seal] then
		echo.seal, echo.n, echo.exp = seal, math.min(MAX, echo.n + 1), now + DURATION
	end
	echo.exact = false
	self:MarkDirty()
end

local function nearSeal(self, t)
	local c = self.sealCastAt
	return c ~= nil and math.abs(t - c) <= SEAL_NEAR
end

-- A swing nothing changed with. Until swings and buff changes have been seen together, every
-- swing counts (the client may not report the change at all).
local function settle(self, now)
	if not pendingSwing or now - pendingSwing <= PAIR then return end
	local t = pendingSwing
	pendingSwing = nil
	if nearSeal(self, t) then
		landed(self, t) -- you switched seals right then: its buff change may have hidden the hit's
	elseif swingsPair then
		unpaired = unpaired + 1
		if unpaired >= UNPAIRED_MAX then swingsPair = false end
	else
		landed(self, t)
	end
end

local function paired(self, t)
	swingsPair, unpaired, pendingSwing = true, 0, nil
	landed(self, t)
end

function PP:OnSwing()
	if not self:EchoOn() then return end
	local now = GetTime()
	settle(self, now + 1)
	if now - lastAuraAt <= PAIR then
		paired(self, now)
	elseif nearSeal(self, now) then
		landed(self, now)
	else
		pendingSwing = now
		C_Timer.After(PAIR + 0.05, function() settle(self, GetTime()) end)
	end
end

function PP:OnPlayerAuraChanged()
	local now = GetTime()
	if self.sealCastAt and now - self.sealCastAt >= 0 and now - self.sealCastAt <= SEAL_OWN then return end
	lastAuraAt = now
	if pendingSwing and now - pendingSwing <= PAIR then paired(self, pendingSwing) end
end

---------------------------------------------------------------------------
-- The echo light
---------------------------------------------------------------------------
local function swapTarget(self, from)
	local to = (from == "RIGHTEOUSNESS") and "COMMAND" or "RIGHTEOUSNESS"
	return self:KnowsSeal(to) and to or nil
end

function PP:EvaluateEcho()
	local st = self.state.echo
	wipe(st)
	if not self:EchoOn() then
		echo.n, echo.seal, echo.exp, pendingSwing = 0, nil, nil, nil
		st.shown, st.status = false, "na"
		return
	end
	st.shown = true
	local now = GetTime()
	self:SyncEchoes(now)
	if echo.n > 0 and (echo.exp or 0) <= now then echo.n, echo.seal, echo.exp = 0, nil, nil end
	local active = self:CurrentSeal()
	st.n, st.seal, st.active, st.exact, st.paired = echo.n, echo.seal, active, echo.exact, swingsPair
	if echo.n > 0 then st.exp = echo.exp; st.left = echo.exp - now end
	if echo.n > 0 and active and echo.seal ~= active then
		st.status, st.armed = "ok", true                      -- switched: your next hit releases them
	elseif echo.n >= MAX then
		st.status, st.full, st.swapTo = "warn", true, swapTarget(self, echo.seal) -- switch now
	elseif echo.n > 0 then
		st.status = "ok"
	else
		st.status = "idle"
	end
end

function PP:EchoDebugLine()
	local st = self.state.echo or {}
	return "Echoes: on=" .. tostring(self:EchoOn()) .. " talent=" .. tostring(self:HasUnsealedWrath())
		.. " seen=" .. tostring(seenEcho) .. " count=" .. tostring(echo.n) .. " of " .. tostring(echo.seal)
		.. " exact=" .. tostring(echo.exact) .. " light=" .. tostring(st.status)
		.. " misses told apart=" .. tostring(swingsPair) .. " drawn by game=" .. tostring(self.echoEngine or false)
		.. (self.echoEngineFailed and (" (" .. self.echoEngineFailed .. ")") or "")
end

local function reset()
	echo.n, echo.seal, echo.exp, echo.exact = 0, nil, nil, nil
	pendingSwing = nil
end

-- Paladins swing one weapon; off-hand swings never store anything.
PP:On("PLAYER_SWING", function(self, _, swingType)
	if issecret(swingType) then swingType = nil end
	local MH = Enum and Enum.PlayerSwingType and Enum.PlayerSwingType.MainHand
	if MH == nil or swingType == nil or swingType == MH then self:OnSwing() end
end)
PP:On("UNIT_AURA", function(self, unit)
	if unit == "player" then self:OnPlayerAuraChanged() end
end)
PP:On("PLAYER_DEAD", reset)
