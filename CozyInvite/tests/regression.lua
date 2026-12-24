-- Offline only. Run from AddOns with lua CozyInvite/tests/regression.lua
assert(not GetBuildInfo)
local BAG, OTHER = 1000, 2000
local now, handler, invited, chat = 100, nil, {}, {}
local grouped, leader = false, false
local function noop() end
GetTime = function() return now end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
wipe = function(t) for k in pairs(t) do t[k] = nil end end
Ambiguate = function(name) return name end
UnitName = function() return "Me" end
IsInGroup = function() return grouped end
IsInRaid = function() return false end
IsInInstance = function() return false end
InCombatLockdown = function() return false end
UnitIsGroupLeader = function() return leader end
GetNumGroupMembers = function() return grouped and 2 or 0 end
GetNumSubgroupMembers = function() return 0 end
GetItemSpell = function() return "Cozy Sleeping Bag", BAG end
GetSpellInfo = function(id) return id == BAG and "Cozy Sleeping Bag" or id == OTHER and "Sleeping Bag" or "Fireball" end
InviteUnit = function(name) invited[#invited + 1] = name end
C_Timer = { After = noop, NewTicker = function() return { Cancel = noop } end }
SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) chat[#chat + 1] = msg end }
CreateFrame = function()
	return setmetatable({ SetScript = function(_, what, fn) if what == "OnEvent" then handler = fn end end },
		{ __index = function() return noop end })
end
local ns = { UI = setmetatable({}, { __index = function() return noop end }) }
assert(loadfile("CozyInvite/Core.lua"))("CozyInvite", ns)
local function fire(event, ...) handler(nil, event, ...) end
local function whisper(name) fire("CHAT_MSG_WHISPER", "inv", name) end
fire("ADDON_LOADED", "CozyInvite")
ns.db.announce = false

-- No bag: nobody is invited, and nothing you didn't cast turns auto-invite on.
whisper("Ann")
for _, spell in ipairs({ BAG, OTHER }) do
	fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-x", spell)
	assert(not ns.state.active, "A bag report with no cast bar must not turn auto-invite on")
	whisper("Ann")
end
assert(#invited == 0)

-- Debug says an invite isn't ours.
SlashCmdList.COZYINVITE("debug")
whisper("Ann")
assert(#invited == 0 and chat[#chat]:find("isn't from Cozy Invite", 1, true))
SlashCmdList.COZYINVITE("debug")

-- A cast that starts and fails, or that you cancel the offer for, leaves it off.
fire("UNIT_SPELLCAST_START", "player", "cast-1", BAG)
fire("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-1", BAG)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", BAG)
assert(not ns.state.active)
fire("UNIT_SPELLCAST_START", "player", "cast-2", BAG)
ns.Choose("off")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", BAG)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", BAG)
assert(not ns.state.active)

-- In someone else's group as the cast starts: no offer, so still off if you leave it mid-cast.
grouped = true
fire("UNIT_SPELLCAST_START", "player", "cast-3", BAG)
grouped = false
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", BAG)
assert(not ns.state.active)

-- Your own bag: invites go out, and chat says each one is ours.
fire("UNIT_SPELLCAST_START", "player", "cast-4", BAG)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-4", BAG)
assert(ns.state.active)
whisper("Ann")
assert(#invited == 1 and invited[1] == "Ann")
assert(chat[#chat]:find("Cozy Invite", 1, true) and chat[#chat]:find("invited Ann", 1, true))

-- Time's up: off again.
now = now + ns.db.minutes * 60
whisper("Bob")
assert(#invited == 1 and not ns.state.active)
print("Only your own bag turns auto-invite on, and every invite is announced: passed")
