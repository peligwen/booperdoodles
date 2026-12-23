-- PallyProof: slash commands and key binding names.

local _, ns = ...
local PP = ns.PP

BINDING_HEADER_PALLYPROOF = "PallyProof"
_G["BINDING_NAME_CLICK PallyProofButton:LeftButton"] = "Do the next thing (buff up for the pull)"
BINDING_NAME_PALLYPROOF_TOGGLE = "Open/close assignments"

local function findKey(list, word, labelOf)
	word = word:lower()
	for k, v in pairs(list) do
		local label = labelOf(k, v):lower()
		if label == word or label:sub(1, #word) == word then return k end
	end
	return nil
end

-- A group member by full or first name.
local function findPlayer(word)
	word = word:lower()
	for _, u in ipairs(PP.roster) do
		local n = u.name:lower()
		if n == word or n:match("^(%S+)") == word then return u end
	end
	return nil
end

local HELP = {
	"|cff4fc3f7/proof|r - assignments window",
	"|cff4fc3f7/proof status|r - what's left before the pull",
	"|cff4fc3f7/proof auto|r - auto-assign blessings, auras, judgements",
	"|cff4fc3f7/proof report|r - post assignments to raid/party chat",
	"|cff4fc3f7/proof tank|r | |cff4fc3f7notank|r | |cff4fc3f7role auto|r - Righteous Fury always on / always off / follow your spec (default)",
	"|cff4fc3f7/proof judge|r wisdom|light|crusader|justice|none [player]",
	"|cff4fc3f7/proof aura|r devotion|retribution|concentration|shadow|frost|fire|sanctity|none [player]",
	"|cff4fc3f7/proof bless|r <player> kings|wisdom|might|light|sanctuary|clear - your blessing for one player (overrides the spec pick)",
	"|cff4fc3f7/proof specs|r [on|off] - who's which spec (Enhancement, Feral and Retribution get Might before Wisdom); on by default",
	"|cff4fc3f7/proof greater|r [on|off|auto] - Greater Blessings for whole classes (no word: switch). Or click the blessings light.",
	"|cff4fc3f7/proof threshold|r <minutes> - re-bless below this (now %d)",
	"|cff4fc3f7/proof lock|r | |cff4fc3f7unlock|r | |cff4fc3f7hide|r | |cff4fc3f7show|r | |cff4fc3f7reset|r | |cff4fc3f7scale|r <0.5-2> - the bar",
	"|cff4fc3f7/proof sound|r - ready sound on/off",
	"|cff4fc3f7/proof debug|r - what PallyProof can see (for bug reports)",
}

local function setFor(words, i, kind)
	local target = PP.player
	if words[i] then
		local u = findPlayer(table.concat(words, " ", i))
		if not u then
			PP:Print("no group member called " .. table.concat(words, " ", i) .. ".")
			return nil
		end
		target = u.name
	end
	if not PP:CanControl(target) then
		PP:Print("only the leader or an assistant can change " .. target .. "'s " .. kind .. ".")
		return nil
	end
	return target
end

SLASH_PALLYPROOF1 = "/proof"
SLASH_PALLYPROOF2 = "/pallyproof"
SlashCmdList.PALLYPROOF = function(msg)
	local words = {}
	for w in (msg or ""):gmatch("%S+") do words[#words + 1] = w end
	local cmd = (words[1] or ""):lower()
	local db = PP.db

	if cmd == "" then
		PP:ToggleWindow()
	elseif cmd == "help" or cmd == "?" then
		for _, line in ipairs(HELP) do PP:Print(line:format(db.threshold)) end
	elseif cmd == "status" then
		local ok, err = pcall(PP.Evaluate, PP)
		if not ok then geterrorhandler()(err); return end
		local tasks = PP.state.tasks or {}
		if #tasks == 0 then
			if PP.state.ready then PP:Print("Ready to pull.") end
		else
			for i, t in ipairs(tasks) do PP:Print(i .. ". " .. t.label) end
		end
		local b = PP.state.bless
		if PP.state.blocked then PP:Print("Incomplete - " .. PP.state.blocked) end
		if b and (b.away or 0) > 0 then PP:Print("can't reach: " .. table.concat(b.awayNames, ", ")) end
	elseif cmd == "auto" then
		PP:AutoAssign()
	elseif cmd == "report" then
		PP:Report()
	elseif cmd == "tank" or cmd == "notank" then
		db.role = cmd
		PP.manualTank = nil
		PP:Print(cmd == "tank" and "tank mode: Righteous Fury stays on." or "not tanking: Righteous Fury comes off.")
	elseif cmd == "role" then
		db.role = "auto"
		PP.manualTank = nil
		local spec = PP:SpecName()
		PP:Print("Righteous Fury follows your spec: on in Protection, off in Holy and Retribution, and it switches when you swap specs."
			.. (spec and (" Now: " .. spec .. ".") or " (No talents to go by yet: your group/raid role decides.)"))
		PP:MarkDirty()
	elseif cmd == "greater" then
		local word = (words[2] or ""):lower()
		if word == "on" or word == "off" or word == "auto" then
			PP.char.greater = word
			PP:Print("Greater Blessings: " .. (PP:GreaterText()))
		elseif word == "" then
			PP:ToggleGreater()
		else
			return PP:Print("usage: /proof greater [on|off|auto]")
		end
	elseif cmd == "specs" or cmd == "spec" then
		local word = (words[2] or ""):lower()
		if word == "on" or word == "off" then
			PP:SetSpecs(word == "on")
		elseif word == "" then
			PP:PrintSpecs()
		else
			return PP:Print("usage: /proof specs [on|off]")
		end
	elseif cmd == "debug" then
		PP:DebugReport()
	elseif cmd == "judge" then
		local word = (words[2] or ""):lower()
		local r = (word == "none" or word == "clear") and 0 or findKey(PP.JUDGEMENTS, word, function(_, v) return v.label end)
		if not r then return PP:Print("judge what? wisdom, light, crusader, justice or none.") end
		local who = setFor(words, 3, "judgement")
		if who then
			PP:SetJudge(who, r)
			PP:Print(who .. " judges " .. (r > 0 and PP.JUDGEMENTS[r].label or "nothing") .. ".")
		end
	elseif cmd == "aura" then
		local word = (words[2] or ""):lower()
		local a = (word == "none" or word == "clear") and 0 or findKey(PP.AURAS, word, function(_, v) return v.label end)
		if not a then return PP:Print("which aura? devotion, retribution, concentration, shadow, frost, fire, sanctity or none.") end
		local who = setFor(words, 3, "aura")
		if who then
			PP:SetAura(who, a)
			PP:Print(who .. ": " .. (a > 0 and PP.AURAS[a].label .. " Aura" or "no aura assigned") .. ".")
		end
	elseif cmd == "bless" then
		local word = (words[#words] or ""):lower()
		local b = (word == "clear" or word == "none") and 0 or findKey(PP.BLESSINGS, word, function(_, v) return v.label end)
		local u = (#words >= 3) and findPlayer(table.concat(words, " ", 2, #words - 1))
		if not b or not u then return PP:Print("usage: /proof bless <player> kings|wisdom|might|light|sanctuary|clear") end
		PP:SetPersonal(PP.player, u.classID, u.name, b)
		PP:Print("you bless " .. u.name .. " with " .. (b > 0 and PP.BLESSINGS[b].label or "their class's blessing again") .. ".")
	elseif cmd == "threshold" then
		local n = tonumber(words[2])
		if not n or n < 1 or n > 59 then return PP:Print("give minutes between 1 and 59.") end
		db.threshold = n
		PP:Print("re-blessing anyone under " .. n .. " minutes.")
	elseif cmd == "lock" or cmd == "unlock" then
		db.hud.locked = (cmd == "lock")
		PP:Print(cmd == "lock" and "bar locked." or "bar unlocked: drag the text to move it.")
	elseif cmd == "hide" or cmd == "show" then
		db.hud.hidden = (cmd == "hide")
		if InCombatLockdown() then PP.pendingPlace = true else PP:PlaceHUD() end
	elseif cmd == "reset" then
		db.hud.point, db.hud.x, db.hud.y, db.hud.scale, db.hud.hidden = "CENTER", 0, -200, 1, false
		if InCombatLockdown() then PP.pendingPlace = true else PP:PlaceHUD() end
	elseif cmd == "scale" then
		local n = tonumber(words[2])
		if not n or n < 0.5 or n > 2 then return PP:Print("scale between 0.5 and 2.") end
		db.hud.scale = n
		if InCombatLockdown() then PP.pendingPlace = true else PP:PlaceHUD() end
	elseif cmd == "sound" then
		db.readySound = not db.readySound
		PP:Print("ready sound " .. (db.readySound and "on." or "off."))
	else
		PP:Print("unknown command. /proof help")
	end
	PP:MarkDirty()
end
