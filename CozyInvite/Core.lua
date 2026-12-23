-- Cozy Invite
-- While your Cozy Sleeping Bag is down, anyone who whispers you a keyword
-- (default "inv") gets a group invite so they can share the bag's XP buff.
-- People nearby who ask in /say or /yell ("can someone inv me to the bag?")
-- get one too: the line has to mention the bag and ask for an invite.
-- Auto-invite turns itself off when its time is up, when you walk away from
-- the bag, or when you go through a loading screen.
--
--   * Solo: a dialog pops up while the bag is being placed, telling you
--     auto-invite is about to turn on. You can cancel it for this bag, turn it
--     off for the session, or tweak the quick settings.
--   * Group leader: the same dialog asks you to opt in (off unless you choose it).
--   * In someone else's group: the addon stays out of the way.
--
-- Slash commands: /cozy (settings) - /cozy help for the full list.

local ADDON, ns = ...

ns.ITEM_ID = 211527          -- Cozy Sleeping Bag
local DECISION_GRACE = 30    -- seconds a leader has to opt in after the bag is down
local DUPLICATE_WINDOW = 5      -- a repeat whisper this soon is treated as a duplicate
local PENDING_TIMEOUT = 60      -- an unanswered invite stops counting toward the group cap
local FULL_REPLY_COOLDOWN = 60  -- tell each player "group is full" at most this often
local LEADER_CONFIRM_DELAY = 2  -- a "not the leader" reading must hold this long to stop auto-invite
local AWAY_DISTANCE = 100       -- yards from where the bag went down that count as leaving it
local REPEAT_GUARD = 55 * 60    -- a bag "finished" report with no cast bar this soon after the last bag is that same bag

local DEFAULTS = {
  enabled = true,
  announce = true,
  message = "Sleeping bag available, PST {kw} for auto invite",
  keywords = "inv, invite",
  minutes = 15,
  convertToRaid = false,
  replyWhenFull = true,
  fullMessage = "Sorry, the group is full right now!",
  anyWhisper = false,
  stopWhenAway = true,                      -- close the window when you walk away from the bag
  listenSay = true,                         -- also invite people who ask in /say or /yell
  bagWords = "bag, bags, sleeping, cozy, rested",
}
ns.DEFAULTS = DEFAULTS

-- A nearby /say or /yell must mention the bag (bagWords) AND ask to get in
-- (one of these, or a whisper keyword).
local ASK_WORDS = { "inv", "invs", "invite", "invites", "inviting", "group", "party", "join", "add" }
-- Lines that look like someone else's bag announcement or a trade ad are skipped.
local OFFER_WORDS = { "pst", "whisper", "whisp", "auto", "lfm", "wts", "w me", "msg me" }

-- Session state (never saved: a /reload or relog starts fresh).
local st = {
  sessionOptOut = false,
  castGUID = nil,       -- the bag cast in progress
  mode = nil,           -- "solo" or "leader" for the bag being placed
  choice = nil,         -- "on", "off" or nil (undecided)
  placedAt = nil,       -- GetTime() when the bag went down, while a decision is open
  active = false,       -- auto-invite window open
  startedAt = 0,
  endsAt = 0,
  anchor = nil,         -- { x, y, instance } where the window opened (the bag), if the game reports it
  invited = 0,
  announcePending = false,
  announced = false,
  recent = {},          -- [sender] = time of last handled whisper
  pending = {},         -- [sender] = time invite was sent (not yet in group)
  waiting = {},         -- requests awaiting confirmation of raid conversion
  fullReplied = {},     -- [sender] = time we last told them the group is full
  leaderCheck = false,  -- a delayed leadership re-check is scheduled
  debug = false,
}
ns.state = st

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

function ns.Print(msg, ...)
  if select("#", ...) > 0 then msg = msg:format(...) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff9fd3ffCozy Invite|r: " .. msg)
end
local Print = ns.Print

-- Extra detail while /cozy debug is on.
local function Trace(msg, ...)
  if st.debug then Print("|cff999999" .. msg .. "|r", ...) end
end

local function SendChat(msg, chatType, target)
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  send(msg, chatType, nil, target)
end

local function InvitePlayer(name)
  local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
  invite(name)
end

local function MakeRaid()
  local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
  convert()
end

local function SpellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function Normalize(s)
  s = (s or ""):lower():gsub("%p", " "):gsub("%s+", " ")
  return strtrim(s)
end

function ns.KeywordList()
  local list = {}
  for kw in (ns.db.keywords or ""):gmatch("[^,]+") do
    kw = Normalize(kw)
    if kw ~= "" then list[#list + 1] = kw end
  end
  if #list == 0 then list[1] = "inv" end
  return list
end

function ns.MatchesKeyword(text)
  if ns.db.anyWhisper then return true end
  local msg = Normalize(text)
  for _, kw in ipairs(ns.KeywordList()) do
    if msg == kw or msg:sub(1, #kw + 1) == kw .. " " then return true end
  end
  return false
end

function ns.BagWordList()
  local list = {}
  for w in (ns.db.bagWords or ""):gmatch("[^,]+") do
    w = Normalize(w)
    if w ~= "" then list[#list + 1] = w end
  end
  if #list == 0 then list[1] = "bag" end
  return list
end

-- Whole words or phrases only: "inv" must not match "inventory".
local function HasWord(padded, word)
  return padded:find(" " .. word .. " ", 1, true) ~= nil
end

-- Is this /say or /yell someone asking to get into the bag?
-- Returns true, or false plus a reason (for /cozy debug).
function ns.MatchesNearby(text)
  local padded = " " .. Normalize(text) .. " "
  local bagWords, isBagWord = ns.BagWordList(), {}
  local mentionsBag = false
  for _, w in ipairs(bagWords) do
    isBagWord[w] = true
    if HasWord(padded, w) then mentionsBag = true end
  end
  if not mentionsBag then return false, nil end -- not about the bag; stay quiet

  for _, w in ipairs(OFFER_WORDS) do
    if HasWord(padded, w) then return false, "it looks like an announcement or ad" end
  end
  for _, w in ipairs(ASK_WORDS) do
    if HasWord(padded, w) then return true end
  end
  for _, kw in ipairs(ns.KeywordList()) do
    -- A whisper keyword that is also a bag word ("bag") would match every mention.
    if not isBagWord[kw] and HasWord(padded, kw) then return true end
  end
  return false, "it doesn't ask for an invite"
end

function ns.FormatMessage()
  local kw = ns.KeywordList()[1]
  local msg = (ns.db.message or "")
    :gsub("{kw}", function() return kw end)
    :gsub("{min}", function() return tostring(ns.db.minutes) end)
  msg = msg:gsub("|", ""):gsub("[\r\n]+", " ")
  msg = strtrim(msg)
  if #msg > 250 then msg = msg:sub(1, 250) end
  return msg
end

-- "solo", "leader" or "member" (in a group someone else leads)
function ns.GroupRole()
  if not IsInGroup() then return "solo" end
  if UnitIsGroupLeader("player") then return "leader" end
  -- A "group" that is only us (e.g. while an invite is out or just failed) is still ours.
  if GetNumGroupMembers() <= 1 then return "solo" end
  return "member"
end

function ns.IsGroupMember(fullName)
  if not IsInGroup() then return false end
  local short = Ambiguate(fullName, "none")
  local raid = IsInRaid()
  local prefix = raid and "raid" or "party"
  local n = raid and GetNumGroupMembers() or GetNumSubgroupMembers()
  for i = 1, n do
    local name = GetUnitName(prefix .. i, true)
    if name and (name == short or name == fullName) then return true end
  end
  return false
end

local function PendingCount()
  local now, n = GetTime(), 0
  for name, t in pairs(st.pending) do
    if now - t > PENDING_TIMEOUT then st.pending[name] = nil else n = n + 1 end
  end
  return n
end

---------------------------------------------------------------------------
-- Recognising the bag
---------------------------------------------------------------------------

local bagSpells = {}            -- spellIDs confirmed this session
local itemSpellName, itemName   -- lower-cased, resolved lazily from the item

local function ResolveItem()
  if not itemSpellName then
    local getItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    local name, id = getItemSpell and getItemSpell(ns.ITEM_ID)
    if name then
      itemSpellName = name:lower()
      if id then bagSpells[id] = true end
    end
  end
  if not itemName then
    local getName = (C_Item and C_Item.GetItemNameByID) or (GetItemInfo and function(id) return (GetItemInfo(id)) end)
    local name = getName and getName(ns.ITEM_ID)
    if name then itemName = name:lower() end
  end
  if (not itemSpellName or not itemName) and C_Item and C_Item.RequestLoadItemDataByID then
    C_Item.RequestLoadItemDataByID(ns.ITEM_ID)
  end
end

function ns.IsBagSpell(spellID)
  if not spellID then return false end
  if bagSpells[spellID] then return true end
  local name = SpellName(spellID)
  if not name then return false end
  ResolveItem()
  local lname = name:lower()
  if lname == itemSpellName or lname == itemName or lname:find("sleeping bag", 1, true) then
    bagSpells[spellID] = true
    return true
  end
  return false
end

---------------------------------------------------------------------------
-- Placing the bag
---------------------------------------------------------------------------

local function ResetBag()
  st.castGUID, st.mode, st.choice, st.placedAt = nil, nil, nil, nil
end

function ns.OnCastStart(castGUID, spellID)
  if not ns.IsBagSpell(spellID) then return end
  ResetBag()
  st.castGUID = castGUID
  if not ns.db.enabled or st.sessionOptOut then return end
  local role = ns.GroupRole()
  if role == "member" then
    Print("you're in someone else's group, so auto-invite stays off for this bag.")
    return
  end
  st.mode = role
  st.choice = (role == "solo") and "on" or nil   -- solo: on unless cancelled; leader: off unless chosen
  ns.UI.ShowDialog(role, false)
end

function ns.OnCastFailed(castGUID)
  if not st.castGUID or castGUID ~= st.castGUID then return end
  ns.UI.HideDialog()
  ResetBag()
end

function ns.OnCastSucceeded(castGUID, spellID)
  if not ns.IsBagSpell(spellID) then return end
  -- The bag has a 15-second cast, so a real placement comes with a cast bar we
  -- saw start. A "finished" report without one, this soon after the last bag,
  -- is that same bag reporting again: it must not reopen or restart the
  -- window, or turn it on after you chose "Not this time".
  local now = GetTime()
  local fromCast = st.castGUID ~= nil and castGUID == st.castGUID
  if not fromCast and st.lastPlaced and now - st.lastPlaced < REPEAT_GUARD then
    Trace("ignored a repeat report for the bag that's already down.")
    return
  end
  st.lastPlaced = now
  if not ns.db.enabled or st.sessionOptOut then ResetBag() return end
  local role = ns.GroupRole()
  if role == "member" then
    ns.UI.HideDialog()
    ResetBag()
    return
  end
  if not st.mode then -- no cast bar was seen (instant use): decide now
    st.mode = role
    st.choice = (role == "solo") and "on" or nil
  end
  st.castGUID = nil
  st.placedAt = GetTime()

  if st.choice == "on" then
    ns.UI.HideDialog()
    ns.Activate()
  elseif st.choice == "off" then
    ns.UI.HideDialog()
    ResetBag()
  else
    -- A group leader who hasn't answered yet: keep the offer up a little longer.
    ns.UI.ShowDialog(st.mode, true)
    local placedAt = st.placedAt
    C_Timer.After(DECISION_GRACE, function()
      if st.placedAt == placedAt and st.choice == nil then
        ns.UI.HideDialog()
        ResetBag()
      end
    end)
  end
end

-- Called by the dialog buttons: "on", "off" (this bag) or "session".
function ns.Choose(choice)
  if choice == "session" then
    st.sessionOptOut = true
    ns.UI.HideDialog()
    ResetBag()
    if st.active then ns.Deactivate("turned off for this session", true) end
    Print("auto-invite is off until you log out or /reload. Type /cozy on to turn it back on.")
    return
  end
  st.choice = choice
  ns.UI.HideDialog()
  if choice == "off" then
    Print("skipping auto-invite for this bag (/cozy start turns it on anyway).")
    if st.placedAt then ResetBag() end
  elseif st.placedAt then -- the bag is already down
    ns.Activate()
  end
end

-- The placement dialog was closed with its X or Escape rather than a button:
-- treat that as "Not this time", so closing it never leaves auto-invite on.
function ns.Dismissed()
  if st.castGUID or st.placedAt then ns.Choose("off") end
end

---------------------------------------------------------------------------
-- The auto-invite window
---------------------------------------------------------------------------

local function PlayerPos()
  if not UnitPosition then return nil end
  local ok, y, x, _, instance = pcall(UnitPosition, "player")
  if ok and type(x) == "number" and type(y) == "number" then return x, y, instance end
end

-- Is the auto-invite window still open? If its time is up or you've walked
-- away from the bag, close it now. This runs every second and again before
-- every invite, so a stalled timer can't leave the window open.
function ns.CheckWindow()
  if not st.active then return false end
  if GetTime() >= st.endsAt then
    ns.Deactivate("time's up")
    return false
  end
  local a = st.anchor
  if a and ns.db.stopWhenAway then
    local x, y, instance = PlayerPos()
    if x and (instance ~= a.instance or (x - a.x) ^ 2 + (y - a.y) ^ 2 > AWAY_DISTANCE ^ 2) then
      ns.Deactivate("you walked away from your bag")
      return false
    end
  end
  return true
end

function ns.Tick()
  if ns.CheckWindow() then ns.UI.UpdateToast() end
end

-- A new "minutes" value applies to a window that's already open too.
function ns.ApplyMinutes()
  if not st.active then return end
  st.endsAt = st.startedAt + ns.db.minutes * 60
  ns.Tick() -- closes it straight away if that much time has already passed
end

function ns.Activate()
  ResetBag()
  if ns.GroupRole() == "member" then
    Print("you're not the group leader, so auto-invite can't start.")
    return
  end
  st.active = true
  st.startedAt = GetTime()
  st.endsAt = st.startedAt + ns.db.minutes * 60
  local x, y, instance = PlayerPos()
  st.anchor = x and { x = x, y = y, instance = instance } or nil
  st.invited = 0
  st.announced = false
  st.announcePending = false
  wipe(st.recent)
  wipe(st.pending)
  wipe(st.waiting)
  wipe(st.fullReplied)
  if st.ticker then st.ticker:Cancel() end
  -- pcall: an error in one tick must not stop the timer that closes the window.
  local reported = false
  st.ticker = C_Timer.NewTicker(1, function()
    local ok, err = pcall(ns.Tick)
    if not ok and not reported and geterrorhandler then
      reported = true
      geterrorhandler()(err)
    end
  end)
  Print("auto-invite is ON for %d min. Whispers starting with \"%s\"%s get an invite.",
    ns.db.minutes, table.concat(ns.KeywordList(), "\" or \""),
    ns.db.listenSay and ", and people asking for the bag in /say," or "")
  ns.UI.ShowToast()
  if ns.db.announce then ns.QueueAnnounce() end
end

function ns.Deactivate(reason, quiet)
  if not st.active then return end
  st.active = false
  wipe(st.waiting)
  st.anchor = nil
  if st.ticker then st.ticker:Cancel() st.ticker = nil end
  st.announcePending = false
  ns.DisarmKeyCatcher()
  ns.UI.HideToast()
  if not quiet then
    Print("auto-invite is OFF (%s). Invites sent: %d.", reason or "stopped", st.invited)
  end
end

---------------------------------------------------------------------------
-- /say announcement
--
-- Outside instances the game only lets /say go out as the direct result of a
-- key press or click. So once the bag is down the message waits for your next
-- key press (it still reaches the game as normal), or a click on Announce in
-- the status box, or /cozy say.
---------------------------------------------------------------------------

local keyCatcher = CreateFrame("Frame", "CozyInviteKeyCatcher", UIParent)
keyCatcher:SetAllPoints(UIParent)  -- keyboard only; mouse stays disabled so clicks pass through
keyCatcher:Hide()
keyCatcher:SetScript("OnKeyDown", function()
  if st.announcePending then ns.SendAnnounce() else ns.DisarmKeyCatcher() end
end)

-- Set up once, out of combat: the catcher passes every key on to the game,
-- and only listens while shown. It is never shown unless that setup worked.
local catcherReady = false
local function PrepareKeyCatcher()
  if catcherReady then return true end
  if InCombatLockdown() or not keyCatcher.SetPropagateKeyboardInput then return false end
  if not pcall(keyCatcher.SetPropagateKeyboardInput, keyCatcher, true) then return false end
  if keyCatcher.GetPropagateKeyboardInput and not keyCatcher:GetPropagateKeyboardInput() then return false end
  if not pcall(keyCatcher.EnableKeyboard, keyCatcher, true) then return false end
  catcherReady = true
  return true
end

function ns.ArmKeyCatcher()
  if not PrepareKeyCatcher() then return false end
  keyCatcher:Show()
  return true
end

function ns.DisarmKeyCatcher()
  keyCatcher:Hide()
end

function ns.QueueAnnounce()
  if IsInInstance() then
    ns.SendAnnounce()
    return
  end
  st.announcePending = true
  ns.ArmKeyCatcher()
  ns.UI.UpdateToast()
end

function ns.SendAnnounce()
  local msg = ns.FormatMessage()
  st.announcePending = false
  ns.DisarmKeyCatcher()
  if msg ~= "" then
    SendChat(msg, "SAY")
    st.announced = true
  end
  ns.UI.UpdateToast()
end

---------------------------------------------------------------------------
-- Whispers and group changes
---------------------------------------------------------------------------

local function SendInvite(name, how)
  local isNew = not st.pending[name]
  InvitePlayer(name)
  st.pending[name] = GetTime()
  if isNew then st.invited = st.invited + 1 end
  Trace("invited %s (asked by %s).", name, how or "whisper")
  ns.UI.UpdateToast()
end

-- Stop only if we're still not the leader a moment later; group state can
-- flicker while invites are going out or failing.
function ns.CheckLeadership()
  if st.leaderCheck then return end
  st.leaderCheck = true
  C_Timer.After(LEADER_CONFIRM_DELAY, function()
    st.leaderCheck = false
    if st.active and ns.GroupRole() == "member" then
      ns.Deactivate("someone else is leading your group")
    end
  end)
end

local function CheckRaidRequest(sender, request)
  if st.waiting[sender] ~= request then return end
  local now = GetTime()
  if not st.active or not ns.db.convertToRaid or now >= st.endsAt
      or now >= request.expires or ns.GroupRole() ~= "leader"
      or ns.IsGroupMember(sender) then
    st.waiting[sender] = nil
    return
  end
  if not IsInRaid() then return end
  st.waiting[sender] = nil
  local pending = PendingCount()
  if not st.pending[sender] and GetNumGroupMembers() + pending < 40 then
    SendInvite(sender, request.how)
  end
end

local function IsMe(sender, guid)
  if guid and UnitGUID and guid == UnitGUID("player") then return true end
  return Ambiguate(sender, "none") == UnitName("player")
end

-- Someone asked to join (by whisper, /say or /yell): invite them if there's room.
function ns.TryInvite(sender, how)
  how = how or "whisper"
  if ns.GroupRole() == "member" then
    Trace("not inviting %s: you don't look like the group leader right now.", sender)
    ns.CheckLeadership()
    return
  end
  if ns.IsGroupMember(sender) then
    Trace("not inviting %s: already in your group.", sender)
    return
  end

  local now = GetTime()
  if st.recent[sender] and now - st.recent[sender] < DUPLICATE_WINDOW then
    Trace("not inviting %s: asked again within %ds (%s).", sender, DUPLICATE_WINDOW, how)
    return
  end
  st.recent[sender] = now

  local pendingTotal = PendingCount()
  local others = pendingTotal - (st.pending[sender] and 1 or 0) -- re-inviting someone doesn't add a seat
  local members = IsInGroup() and GetNumGroupMembers() or 1
  local raid = IsInRaid()
  local cap = raid and 40 or 5
  if members + others >= cap then
    if not raid and ns.db.convertToRaid then
      if IsInGroup() then
        local request = { how = how, expires = now + DUPLICATE_WINDOW }
        st.waiting[sender] = request
        MakeRaid()
        C_Timer.After(1, function() CheckRaidRequest(sender, request) end)
        C_Timer.After(DUPLICATE_WINDOW, function()
          if st.waiting[sender] == request then st.waiting[sender] = nil end
        end)
        return
      end
      -- Still solo with invites out: send it; we convert once people join.
    else
      Trace("not inviting %s: group is full.", sender)
      local last = st.fullReplied[sender]
      if ns.db.replyWhenFull and ns.db.fullMessage ~= "" and (not last or now - last >= FULL_REPLY_COOLDOWN) then
        st.fullReplied[sender] = now
        SendChat(ns.db.fullMessage, "WHISPER", sender)
      end
      return
    end
  end

  SendInvite(sender, how)
end

function ns.OnWhisper(text, sender, guid)
  if not st.active or not sender or sender == "" then return end
  if IsMe(sender, guid) then return end
  if not ns.MatchesKeyword(text) then return end
  if not ns.CheckWindow() then return end
  ns.TryInvite(sender, "whisper")
end

-- Nearby players who ask in /say or /yell ("can someone invite me to the bag?").
function ns.OnNearbyChat(text, sender, guid, how)
  if not st.active or not ns.db.listenSay then return end
  if type(text) ~= "string" or not sender or sender == "" then return end
  if IsMe(sender, guid) then return end -- our own announcement mentions the bag too
  local ok, why = ns.MatchesNearby(text)
  if not ok then
    if why then Trace("heard %s in /%s but %s.", sender, how, why) end
    return
  end
  if not ns.CheckWindow() then return end
  ns.TryInvite(sender, "/" .. how)
end

-- The game reports failed invites in system chat ("X is already in a group.",
-- "X declines your group invitation.", ...). Forget those invites so they
-- stop holding a seat and the player can whisper again straight away.
local failPatterns
local function FormatToPattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  local p = fmt:gsub("[%(%)%.%+%-%*%?%[%]]", "%%%0")
  p = p:gsub("%%%d*%$?s", "(.+)")
  return "^" .. p .. "$"
end

local function SamePlayer(key, name)
  return key == name or Ambiguate(key, "none") == name or key:match("^[^%-]+") == name
end

function ns.OnSystemMessage(msg)
  if not st.active or type(msg) ~= "string" then return end
  if not failPatterns then
    failPatterns = {}
    for _, fmt in ipairs({ ERR_ALREADY_IN_GROUP_S, ERR_DECLINE_GROUP_S, ERR_BAD_PLAYER_NAME_S, ERR_IGNORING_YOU_S }) do
      local pat = FormatToPattern(fmt)
      if pat then failPatterns[#failPatterns + 1] = pat end
    end
  end
  for _, pat in ipairs(failPatterns) do
    local name = msg:match(pat)
    if name then
      name = strtrim(name:match("|h%[?([^%]|]+)%]?|h") or name) -- strip a player link if present
      for key in pairs(st.recent) do
        if SamePlayer(key, name) then
          st.recent[key] = nil
          if st.pending[key] then
            st.pending[key] = nil
            st.invited = math.max(0, st.invited - 1)
          end
          Trace("invite to %s didn't go through; they can whisper again any time.", key)
        end
      end
      ns.UI.UpdateToast()
      return
    end
  end
end

function ns.OnRosterUpdate()
  if not st.active then return end
  if IsInRaid() then
    for sender, request in pairs(st.waiting) do CheckRaidRequest(sender, request) end
  end
  -- Give the roster a moment to settle (leader info can lag the first update).
  C_Timer.After(0.5, function()
    if not st.active then return end
    if ns.GroupRole() == "member" then
      ns.CheckLeadership()
      return
    end
    for name in pairs(st.pending) do
      if ns.IsGroupMember(name) then st.pending[name] = nil end
    end
    if ns.db.convertToRaid and IsInGroup() and not IsInRaid() and GetNumGroupMembers() >= 5 then
      MakeRaid()
    end
    ns.UI.UpdateToast()
  end)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local HELP = {
  "/cozy - open settings",
  "/cozy on | off - enable or disable the addon (off is saved)",
  "/cozy session - turn auto-invite off until logout or /reload",
  "/cozy start | stop - open or close the auto-invite window by hand",
  "/cozy say - send your announcement now",
  "/cozy msg <text> - set the announcement ({kw} = first keyword, {min} = minutes)",
  "/cozy kw <word, word> - set whisper keywords",
  "/cozy nearby - toggle inviting people who ask for the bag in /say or /yell",
  "/cozy bagwords <word, word> - words that count as mentioning the bag in /say",
  "/cozy min <1-60> - minutes auto-invite stays on (also changes one already running)",
  "/cozy away - toggle turning auto-invite off when you walk away from the bag",
  "/cozy test - preview the placement dialog",
  "/cozy debug - print your spell casts and why someone didn't get an invite",
}

SLASH_COZYINVITE1 = "/cozy"
SLASH_COZYINVITE2 = "/cozyinvite"
SlashCmdList.COZYINVITE = function(input)
  local cmd, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local db = ns.db

  if cmd == "" or cmd == "config" or cmd == "settings" or cmd == "options" then
    ns.UI.ShowDialog("settings")
  elseif cmd == "on" or cmd == "enable" then
    db.enabled = true
    st.sessionOptOut = false
    Print("enabled. Auto-invite will be offered next time you place your bag.")
  elseif cmd == "off" or cmd == "disable" then
    db.enabled = false
    ns.Deactivate("addon disabled", true)
    Print("disabled. Type /cozy on to turn it back on.")
  elseif cmd == "session" then
    ns.Choose("session")
  elseif cmd == "stop" then
    if st.active then ns.Deactivate("stopped") else Print("auto-invite isn't running.") end
  elseif cmd == "start" then
    ns.Activate()
  elseif cmd == "say" or cmd == "announce" then
    if st.active then
      ns.SendAnnounce()
    else
      local msg = ns.FormatMessage()
      if msg ~= "" then SendChat(msg, "SAY") end
    end
  elseif cmd == "msg" or cmd == "message" then
    if rest ~= "" then db.message = rest end
    Print("announcement: %s", ns.FormatMessage())
  elseif cmd == "kw" or cmd == "keywords" then
    if rest ~= "" then db.keywords = rest end
    Print("whisper keywords: %s", table.concat(ns.KeywordList(), ", "))
  elseif cmd == "nearby" or cmd == "listen" then
    local arg = rest:lower()
    if arg == "on" then db.listenSay = true
    elseif arg == "off" then db.listenSay = false
    else db.listenSay = not db.listenSay end
    Print("asking in /say or /yell %s.", db.listenSay and "|cff7fff7fgets an invite|r" or "|cffff7f7fis ignored|r (whispers only)")
  elseif cmd == "bagwords" or cmd == "bw" then
    if rest ~= "" then db.bagWords = rest end
    Print("/say must mention one of: %s", table.concat(ns.BagWordList(), ", "))
  elseif cmd == "min" or cmd == "minutes" then
    local n = tonumber(rest)
    if n then db.minutes = math.max(1, math.min(60, math.floor(n))) end
    Print("auto-invite stays on for %d min%s.", db.minutes, st.active and " (this one too)" or "")
    ns.ApplyMinutes()
  elseif cmd == "away" then
    local arg = rest:lower()
    if arg == "on" then db.stopWhenAway = true
    elseif arg == "off" then db.stopWhenAway = false
    else db.stopWhenAway = not db.stopWhenAway end
    Print("walking %d+ yards from your bag %s.", AWAY_DISTANCE,
      db.stopWhenAway and "|cff7fff7fturns auto-invite off|r" or "|cffff7f7fdoesn't turn auto-invite off|r")
    ns.CheckWindow()
  elseif cmd == "test" or cmd == "preview" then
    ns.UI.ShowDialog(ns.GroupRole() == "leader" and "leader" or "solo", false, true)
  elseif cmd == "debug" then
    st.debug = not st.debug
    Print("debug %s.", st.debug and "on: your spell casts will be printed" or "off")
  else
    Print("commands:")
    for _, line in ipairs(HELP) do DEFAULT_CHAT_FRAME:AddMessage("   " .. line) end
  end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
local function Register(event, unit)
  if unit then
    pcall(ev.RegisterUnitEvent, ev, event, unit)
  else
    pcall(ev.RegisterEvent, ev, event)
  end
end

Register("ADDON_LOADED")
Register("PLAYER_LOGIN")
Register("PLAYER_ENTERING_WORLD")
Register("PLAYER_REGEN_ENABLED")
Register("UNIT_SPELLCAST_START", "player")
Register("UNIT_SPELLCAST_SUCCEEDED", "player")
Register("UNIT_SPELLCAST_INTERRUPTED", "player")
Register("UNIT_SPELLCAST_FAILED", "player")
Register("CHAT_MSG_WHISPER")
Register("CHAT_MSG_SAY")
Register("CHAT_MSG_YELL")
Register("CHAT_MSG_SYSTEM")
Register("GROUP_ROSTER_UPDATE")
Register("PARTY_LEADER_CHANGED")

local function DebugCast(label, spellID)
  if st.debug and spellID then
    Print("%s: %s (spell %d)", label, tostring(SpellName(spellID)), spellID)
  end
end

ev:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... == ADDON then
      CozyInviteDB = CozyInviteDB or {}
      for k, v in pairs(DEFAULTS) do
        if CozyInviteDB[k] == nil then CozyInviteDB[k] = v end
      end
      ns.db = CozyInviteDB
    end
  elseif event == "PLAYER_LOGIN" then
    ResolveItem()
    PrepareKeyCatcher()
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- A loading screen (hearth, portal, dungeon) means you've left the bag behind.
    if st.active and ns.db.stopWhenAway then ns.Deactivate("you left your bag behind") end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if st.announcePending then ns.ArmKeyCatcher() end
  elseif event == "UNIT_SPELLCAST_START" then
    local _, castGUID, spellID = ...
    DebugCast("cast start", spellID)
    ns.OnCastStart(castGUID, spellID)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local _, castGUID, spellID = ...
    DebugCast("cast done", spellID)
    ns.OnCastSucceeded(castGUID, spellID)
  elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
    local _, castGUID = ...
    ns.OnCastFailed(castGUID)
  elseif event == "CHAT_MSG_WHISPER" then
    local text, sender = ...
    ns.OnWhisper(text, sender, (select(12, ...)))
  elseif event == "CHAT_MSG_SAY" or event == "CHAT_MSG_YELL" then
    local text, sender = ...
    ns.OnNearbyChat(text, sender, (select(12, ...)), event == "CHAT_MSG_SAY" and "say" or "yell")
  elseif event == "CHAT_MSG_SYSTEM" then
    ns.OnSystemMessage((...))
  elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
    ns.OnRosterUpdate()
  end
end)
