-- QuickTurnIn: one key clicks through quest turn-ins.
-- Made for repeatables like Scourgestones: talk to the NPC, keep pressing,
-- and it picks the quest, hands the items in and takes the reward.

local ADDON = ...

BINDING_HEADER_QUICKTURNIN = "QuickTurnIn"
BINDING_NAME_QUICKTURNIN_ADVANCE = "Advance quest dialog"

local db
local gossipOpen = false
local questStage -- "greeting", "detail", "progress" or "reward" while the quest window is up

local function Print(msg)
  print("|cff66ccffQuickTurnIn|r: " .. msg)
end

local function Say(msg)
  if UIErrorsFrame then UIErrorsFrame:AddMessage(msg, 1, 0.82, 0) else Print(msg) end
end

---------------------------------------------------------------------------
-- What does the next press do?
-- Each step returns a function to run, or nil plus a reason.
---------------------------------------------------------------------------

-- Repeatables first (that's what this is for), then normal quests, then grey ones.
local function Rank(isTrivial, repeatable, isIgnored)
  if isIgnored then return nil end
  if repeatable then return 2 end
  if not isTrivial then return 1 end
  return 0
end

local NOTHING = "Nothing to turn in here."

local function GossipStep()
  local G = C_GossipInfo
  if not G then return nil end
  -- A finished quest beats everything.
  for _, q in ipairs(G.GetActiveQuests() or {}) do
    if q.isComplete then
      local id = q.questID
      return function() G.SelectActiveQuest(id) end
    end
  end
  local bestID, bestRank
  for _, q in ipairs(G.GetAvailableQuests() or {}) do
    local r = Rank(q.isTrivial, q.repeatable, q.isIgnored)
    if r and (not bestRank or r > bestRank) then bestID, bestRank = q.questID, r end
  end
  if bestID then
    return function() G.SelectAvailableQuest(bestID) end
  end
  return nil, NOTHING
end

-- Some NPCs show a plain quest list instead of a gossip window.
local function GreetingStep()
  for i = 1, (GetNumActiveQuests and GetNumActiveQuests() or 0) do
    local _, isComplete = GetActiveTitle(i)
    if isComplete then
      return function() SelectActiveQuest(i) end
    end
  end
  local bestIndex, bestRank
  for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
    local r = 1
    if GetAvailableQuestInfo then
      local isTrivial, _, repeatable = GetAvailableQuestInfo(i)
      r = Rank(isTrivial, repeatable, false)
    end
    if not bestRank or r > bestRank then bestIndex, bestRank = i, r end
  end
  if bestIndex then
    return function() SelectAvailableQuest(bestIndex) end
  end
  return nil, NOTHING
end

local function DetailStep()
  if QuestFlagsPVP and QuestFlagsPVP() then
    return nil, "This quest flags you for PvP - accept it yourself."
  end
  if QuestGetAutoAccept and QuestGetAutoAccept() then
    -- Already accepted by the game; just acknowledge and close.
    return function()
      if AcknowledgeAutoAcceptQuest then AcknowledgeAutoAcceptQuest() end
      if CloseQuest then CloseQuest() end
    end
  end
  return function() AcceptQuest() end
end

local function ProgressStep()
  if IsQuestCompletable() then
    return function() CompleteQuest() end
  end
  return nil, "You don't have everything this quest needs."
end

local function RewardStep()
  local choices = GetNumQuestChoices() or 0
  local choice = (QuestInfoFrame and QuestInfoFrame.itemChoice) or 0
  if choices == 1 then choice = 1 end
  if choices > 1 and choice == 0 then
    return nil, "Pick a reward, then press again."
  end
  if GetQuestMoneyToGet and (GetQuestMoneyToGet() or 0) > 0 then
    return nil, "This quest costs gold - click Complete Quest yourself."
  end
  return function() GetQuestReward(choice) end
end

local function NextStep()
  if questStage == "reward" then return RewardStep() end
  if questStage == "progress" then return ProgressStep() end
  if questStage == "detail" then return DetailStep() end
  if questStage == "greeting" then return GreetingStep() end
  if gossipOpen then return GossipStep() end
  return nil
end

-- Bound in Key Bindings > AddOns, and borrowed by the Interact key (below).
function QuickTurnIn_Advance()
  local step, why = NextStep()
  if step then
    step()
  elseif why then
    Say(why)
  end
end

---------------------------------------------------------------------------
-- The Interact key: while a quest window has something to do, it advances
-- the window instead. Once the window closes it goes back to interacting,
-- so mashing one key keeps turning in stacks.
---------------------------------------------------------------------------

local binder = CreateFrame("Frame")
local bound = false

local function InteractKeys()
  local keys = {}
  -- Read the plain binding table, so overrides (ours or another addon's) don't show up.
  local index = C_KeyBindings and C_KeyBindings.GetBindingIndex and C_KeyBindings.GetBindingIndex("INTERACTTARGET")
  if index and GetBinding then
    local _, _, key1, key2 = GetBinding(index)
    if key1 and key1 ~= "" then keys[#keys + 1] = key1 end
    if key2 and key2 ~= "" then keys[#keys + 1] = key2 end
  end
  if #keys == 0 then
    for _, key in ipairs({ GetBindingKey("INTERACTTARGET") }) do keys[#keys + 1] = key end
  end
  return keys
end

local function Release()
  if bound and not InCombatLockdown() then
    ClearOverrideBindings(binder)
    bound = false
  end
end

local function Sync()
  if InCombatLockdown() then return end
  local want = db and db.interactKey and NextStep() ~= nil
  if not want then
    Release()
    return
  end
  ClearOverrideBindings(binder)
  for _, key in ipairs(InteractKeys()) do
    SetOverrideBinding(binder, true, key, "QUICKTURNIN_ADVANCE")
  end
  bound = true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local STAGE = {
  QUEST_GREETING = "greeting",
  QUEST_DETAIL = "detail",
  QUEST_PROGRESS = "progress",
  QUEST_COMPLETE = "reward",
}

local function KeyText(key)
  return (GetBindingText and GetBindingText(key)) or key
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON then return end
    QuickTurnInDB = QuickTurnInDB or {}
    db = QuickTurnInDB
    if db.interactKey == nil then db.interactKey = true end
    events:UnregisterEvent("ADDON_LOADED")
    return
  elseif event == "PLAYER_LOGIN" then
    if not db.welcomed then
      db.welcomed = true
      local key = InteractKeys()[1]
      if key then
        Print("ready. At a quest NPC, keep pressing " .. KeyText(key) .. " (Interact) to turn in. /turnin for options.")
      else
        Print("ready. Bind a key under Options > Keybindings > AddOns, or give Interact With Target a key. /turnin for options.")
      end
    end
    return
  elseif event == "PLAYER_REGEN_DISABLED" then
    -- Hand the Interact key back before combat locks bindings.
    Release()
    return
  elseif event == "GOSSIP_SHOW" then
    gossipOpen = true
  elseif event == "GOSSIP_CLOSED" then
    gossipOpen = false
  elseif STAGE[event] then
    questStage = STAGE[event]
  elseif event == "QUEST_FINISHED" then
    questStage = nil
  elseif event == "PLAYER_ENTERING_WORLD" then
    gossipOpen, questStage = false, nil
  end
  Sync()
end)

for _, e in ipairs({
  "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "GOSSIP_SHOW", "GOSSIP_CLOSED",
  "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE",
  "QUEST_FINISHED", "QUEST_ITEM_UPDATE",
}) do
  events:RegisterEvent(e)
end

---------------------------------------------------------------------------
-- /turnin
---------------------------------------------------------------------------

SLASH_QUICKTURNIN1 = "/turnin"
SLASH_QUICKTURNIN2 = "/qti"
SlashCmdList.QUICKTURNIN = function(msg)
  local cmd = (msg or ""):lower():match("^%s*(.-)%s*$")
  if cmd == "go" then
    QuickTurnIn_Advance()
  elseif cmd == "interact" then
    db.interactKey = not db.interactKey
    Print("Interact key advances quest windows: " .. (db.interactKey and "ON" or "OFF"))
    if InCombatLockdown() then Print("Takes effect after combat.") end
    Sync()
  else
    local ikeys = {}
    for _, k in ipairs(InteractKeys()) do ikeys[#ikeys + 1] = KeyText(k) end
    local own = GetBindingKey("QUICKTURNIN_ADVANCE")
    Print("commands:")
    print("  /turnin interact - Interact key (" .. (#ikeys > 0 and table.concat(ikeys, ", ") or "not bound")
      .. ") advances quest windows: " .. (db.interactKey and "ON" or "OFF"))
    print("  /turnin go - advance once (for macros)")
    print("  Own key: " .. (own and KeyText(own) or "not set - Options > Keybindings > AddOns > QuickTurnIn"))
  end
end
