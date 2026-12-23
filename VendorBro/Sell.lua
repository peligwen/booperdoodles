-- Sell.lua: selling a run of bag slots to a vendor in one go.
--
-- SellUI.lua picks the slots (Alt-click the first and last, or Alt-drag
-- across them) and shows what would go. This file reads those slots,
-- holds back whatever a safeguard covers, and sells the rest a few at a
-- time, at the same pace as buying (/vb pace).
--
-- The safeguards, all in /vb sell and the panel: the highest quality
-- sold (Rare to start, so Epics stay), gear above an item level, any
-- slot worth more than an amount, anything in an equipment set, and
-- unbound Bind on Equip gear. Whatever happens, an item with no sell
-- price, or one locked (on the cursor, in a trade), is never sold.
--
-- Each sale is checked again just before it goes out: the vendor's
-- window is still open, and the slot still holds the very item picked,
-- by its GUID where the client has one, else by its link. A slot whose
-- item moved is left alone. A bag item used away from a vendor is used
-- or equipped rather than sold, so nothing is sent once the window has
-- closed, not even a retry.
--
-- A sale is done when its item has left the slot. One back in the slot
-- and unlocked was turned down; it is tried once more, then reported.
-- One still locked after a few seconds stops the run.
local ADDON, B = ...

local V = B.Vendor
local S = {}
B.Sell = S

S.TICK = 0.05     -- seconds between looks at the bags while selling, besides the bags' events
S.SETTLE = 0.6    -- a sale back in its slot, unlocked, this long after going out was turned down
S.TIMEOUT = 5     -- a sale still locked this long: the vendor stopped answering
S.TRIES = 2       -- times a sale is tried
S.BUYBACK = 12    -- the vendor's buyback tab holds the last 12 sold

S.QUALITY = {
  [0] = { "Poor", "9d9d9d" },
  [1] = { "Common", "ffffff" },
  [2] = { "Uncommon", "1eff00" },
  [3] = { "Rare", "0070dd" },
  [4] = { "Epic", "a335ee" },
  [5] = { "Legendary", "ff8000" },
  [6] = { "Artifact", "e6cc80" },
  [7] = { "Heirloom", "00ccff" },
}
S.QUALITY_MAX = 5
S.QUALITY_WORDS = {
  grey = 0, gray = 0, poor = 0, junk = 0,
  white = 1, common = 1,
  green = 2, uncommon = 2,
  blue = 3, rare = 3,
  purple = 4, epic = 4,
  orange = 5, legendary = 5,
}

function S.QualityName(q)
  local g = _G["ITEM_QUALITY" .. tostring(q) .. "_DESC"]
  if type(g) == "string" and g ~= "" then return g end
  return S.QUALITY[q] and S.QUALITY[q][1] or ("quality " .. tostring(q))
end

function S.QualityText(q)
  local hex = S.QUALITY[q] and S.QUALITY[q][2] or "ffffff"
  return "|cff" .. hex .. S.QualityName(q) .. "|r"
end

function S.ParseQuality(text)
  text = string.lower(text or "")
  local n = tonumber(text)
  if n then
    n = math.floor(n)
    if n >= 0 and n <= S.QUALITY_MAX then return n end
    return nil
  end
  return S.QUALITY_WORDS[text]
end

------------------------------------------------------------------------
-- Bag slots. A slot's key is bag * 1000 + slot, so keys sort in bag order.
------------------------------------------------------------------------
function S.LastBag()
  return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

function S.NumSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) or 0 end
  if type(GetContainerNumSlots) == "function" then return GetContainerNumSlots(bag) or 0 end
  return nil
end

-- Only the backpack and the bags worn: never the bank, nor the keyring.
function S.ValidSlot(bag, slot)
  if type(bag) ~= "number" or type(slot) ~= "number" then return false end
  if bag < 0 or bag > S.LastBag() or slot < 1 then return false end
  local n = S.NumSlots(bag)
  return n == nil or slot <= n
end

function S.Key(bag, slot)
  return bag * 1000 + slot
end

local function containerInfo(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local i = C_Container.GetContainerItemInfo(bag, slot)
    if type(i) ~= "table" or not i.itemID then return nil end
    return i
  end
  if type(GetContainerItemInfo) == "function" then
    local icon, count, locked, quality, _, _, link, _, noValue, itemID, bound = GetContainerItemInfo(bag, slot)
    if not icon or not itemID then return nil end
    return { stackCount = count, isLocked = locked, quality = quality, hyperlink = link,
      hasNoValue = noValue, itemID = itemID, isBound = bound }
  end
  return nil
end

local function itemInfo(x)
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if type(fn) ~= "function" or x == nil then return nil end
  return fn(x)
end

local function guidAt(bag, slot)
  if not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
  local ok, guid = pcall(function()
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if loc and loc.IsValid and not loc:IsValid() then return nil end
    return C_Item.GetItemGUID(loc)
  end)
  return ok and guid or nil
end

-- What a bag slot holds, read from the client; nil for an empty slot.
--
--   bag, slot, key, itemID, link, name, count
--   quality, ilvl, gear (a weapon or armor), bindType, bound
--   price      copper the vendor pays for one; value, for the stack
--   locked     on the cursor, in a trade, or on its way to a vendor
--   noValue    the game says no vendor buys it
--   loaded     false while the client has yet to load the item
--   guid       the item's own GUID, where the client gives one
function S.Read(bag, slot)
  local ci = containerInfo(bag, slot)
  if not ci then return nil end
  local link = ci.hyperlink
  local name, _, quality, level, _, _, _, _, _, _, price, classID, _, bindType = itemInfo(link or ci.itemID)
  if classID == nil and C_Item and C_Item.GetItemInfoInstant then
    classID = select(6, C_Item.GetItemInfoInstant(ci.itemID))
  end
  local ilvl = level
  if link and C_Item and C_Item.GetDetailedItemLevelInfo then
    local d = C_Item.GetDetailedItemLevelInfo(link)
    if type(d) == "number" and d > 0 then ilvl = d end
  end
  local it = {
    bag = bag, slot = slot, key = S.Key(bag, slot),
    itemID = ci.itemID, link = link, count = ci.stackCount or 1,
    locked = ci.isLocked and true or false,
    noValue = ci.hasNoValue and true or false,
    bound = ci.isBound and true or false,
    guid = guidAt(bag, slot),
    loaded = name ~= nil,
    name = name or (link and string.match(link, "%[(.-)%]")) or ("item:" .. tostring(ci.itemID)),
    ilvl = ilvl, bindType = bindType,
    gear = classID == 2 or classID == 4,   -- weapons and armor
  }
  it.quality = (type(ci.quality) == "number" and ci.quality >= 0) and ci.quality or quality
  it.price = price or 0
  it.value = it.price * it.count
  return it
end

-- Whether two reads are the same item: the same GUID where both have
-- one, else the same link.
function S.Same(a, b)
  if not a or not b or a.itemID ~= b.itemID then return false end
  if a.guid and b.guid then return a.guid == b.guid end
  return a.link == b.link
end

------------------------------------------------------------------------
-- Equipment sets: itemID -> the first set holding it. Every copy of an
-- item in a set is kept, not only the one the set points at. readable
-- is false when this client has no equipment sets to read.
------------------------------------------------------------------------
function S.SetItems()
  local E = C_EquipmentSet
  local out = {}
  if type(E) ~= "table" or type(E.GetEquipmentSetIDs) ~= "function" or type(E.GetItemIDs) ~= "function" then
    return out, false
  end
  local ok, ids = pcall(E.GetEquipmentSetIDs)
  if not ok or type(ids) ~= "table" then return out, false end
  for _, id in ipairs(ids) do
    local name
    if type(E.GetEquipmentSetInfo) == "function" then
      local okN, n = pcall(E.GetEquipmentSetInfo, id)
      if okN and type(n) == "string" then name = n end
    end
    name = name or ("set " .. tostring(id))
    local okI, items = pcall(E.GetItemIDs, id)
    if okI and type(items) == "table" then
      for _, itemID in pairs(items) do
        if type(itemID) == "number" and itemID > 1 and not out[itemID] then out[itemID] = name end
      end
    end
  end
  return out, true
end

------------------------------------------------------------------------
-- Whether a slot is held back, and why: nil to sell it, else the reason,
-- worded to be counted ("2 Epic, 1 in set Tank").
------------------------------------------------------------------------
function S.Judge(it, sets)
  local st = B.Settings()
  if it.locked then return "locked" end
  if it.noValue then return "no sell price" end
  if not it.loaded then return "not loaded yet" end
  if it.price <= 0 then return "no sell price" end
  local maxQ = tonumber(st.sellQuality) or 3
  if type(it.quality) ~= "number" then return "not loaded yet" end
  if it.quality > maxQ then return S.QualityName(it.quality) end
  if st.sellSets and sets and sets[it.itemID] then return "in set " .. sets[it.itemID] end
  local il = tonumber(st.sellIlvl) or 0
  if il > 0 and it.gear and type(it.ilvl) == "number" and it.ilvl > il then
    return "above item level " .. il
  end
  if st.sellKeepBoE and it.gear and it.bindType == 2 and not it.bound then return "unbound BoE" end
  local cap = tonumber(st.sellMaxEach) or 0
  if cap > 0 and it.value > cap then return "worth over " .. B.ShortMoney(cap) end
  return nil
end

-- "2 Epic, 1 in set Tank": reasons counted, most first.
function S.Reasons(list)
  local counts, order = {}, {}
  for _, it in ipairs(list) do
    local w = it.why or "?"
    if not counts[w] then
      counts[w] = 0
      table.insert(order, w)
    end
    counts[w] = counts[w] + 1
  end
  table.sort(order, function(a, b)
    if counts[a] ~= counts[b] then return counts[a] > counts[b] end
    return a < b
  end)
  local parts = {}
  for _, w in ipairs(order) do table.insert(parts, counts[w] .. " " .. w) end
  return table.concat(parts, ", ")
end

------------------------------------------------------------------------
-- A pick: the items in the slots chosen, each judged.
--
--   sel.slots   every item picked, in the order picked
--   sel.sell    those to sell; sel.total, what they come to
--   sel.keep    those held back, each with .why
------------------------------------------------------------------------
local function judgeAll(sel)
  local sets, readable = S.SetItems()
  sel.setsReadable = readable
  sel.sell, sel.keep, sel.total = {}, {}, 0
  for _, it in ipairs(sel.slots) do
    it.why = S.Judge(it, sets)
    if it.why then
      table.insert(sel.keep, it)
    else
      table.insert(sel.sell, it)
      sel.total = sel.total + it.value
    end
  end
  return sel
end

-- keys: a list of { bag, slot }, empty slots and all.
function S.Preview(keys)
  local sel = { slots = {} }
  for _, k in ipairs(keys) do
    local it = S.Read(k.bag, k.slot)
    if it then table.insert(sel.slots, it) end
  end
  return judgeAll(sel)
end

-- Reads a pick again after the bags change or a safeguard does. An item
-- picked that has left its slot leaves the pick; whatever has come into
-- a slot since was never picked and stays out of it.
function S.Refresh(sel)
  local slots = {}
  for _, old in ipairs(sel.slots) do
    local cur = S.Read(old.bag, old.slot)
    if cur and S.Same(old, cur) then table.insert(slots, cur) end
  end
  sel.slots = slots
  return judgeAll(sel)
end

-- Whether a pick sells without the box: worth less than the quick
-- amount, and few enough that all of it stays in the buyback tab.
function S.QuickOK(sel)
  local q = tonumber(B.Settings().sellQuick) or 0
  return q > 0 and #sel.sell > 0 and #sel.sell <= S.BUYBACK and sel.total < q
end

------------------------------------------------------------------------
-- The run.
--
--   S.run.items   { it, state, tries, at, why } per item to sell; state
--                 is wait, sent, sold, failed (why says), gone (moved
--                 from its slot, left alone) or unsent (the run stopped)
--   began, moved, money0 (the purse before), stopping, noRetry, sel
------------------------------------------------------------------------
local function money()
  return type(GetMoney) == "function" and GetMoney() or 0
end

-- Whether the vendor's window is open right now. Both the event and the
-- window must say so: a bag item used without a vendor is used.
function S.VendorOpen()
  if not V.open then return false end
  if type(MerchantFrame) == "table" and MerchantFrame.IsShown and not MerchantFrame:IsShown() then return false end
  return true
end

local function inCombat()
  return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

-- Whether a new pick may start now.
function S.Active()
  if B.Settings().sellOn == false then return false end
  if inCombat() or V.job then return false end
  return S.VendorOpen()
end

local function pace()
  local n = math.floor(tonumber(B.Settings().pace) or 1)
  return math.max(1, math.min(B.PACE_MAX, n))
end

local function useItem(bag, slot)
  if C_Container and C_Container.UseContainerItem then
    C_Container.UseContainerItem(bag, slot)
  elseif type(UseContainerItem) == "function" then
    UseContainerItem(bag, slot)
  end
end

function S.Counts(run)
  local c = { sold = 0, value = 0, failed = {}, gone = 0, unsent = 0, out = 0, wait = 0 }
  for _, e in ipairs(run.items) do
    if e.state == "sold" then
      c.sold = c.sold + 1
      c.value = c.value + e.it.value
    elseif e.state == "failed" then table.insert(c.failed, e)
    elseif e.state == "gone" then c.gone = c.gone + 1
    elseif e.state == "unsent" then c.unsent = c.unsent + 1
    elseif e.state == "sent" then c.out = c.out + 1
    elseif e.state == "wait" then c.wait = c.wait + 1
    end
  end
  return c
end

-- Ends the run and says in chat what it sold. Returns the count sold.
function S.Finish(why)
  local run = S.run
  S.run = nil
  if S.ticker then
    S.ticker:Cancel()
    S.ticker = nil
  end
  if not run then return 0 end
  local c = S.Counts(run)
  local gained = money() - run.money0
  local value = gained > 0 and gained or c.value
  local parts = {
    string.format("sold %d item%s for %s in %.1fs", c.sold, c.sold == 1 and "" or "s",
      B.Money(value), math.max(0, B.Now() - run.began)),
  }
  local keep = run.sel and run.sel.keep or {}
  if #keep > 0 then table.insert(parts, string.format("kept %d: %s", #keep, S.Reasons(keep))) end
  if c.gone > 0 then table.insert(parts, string.format("%d moved, left alone", c.gone)) end
  if #c.failed > 0 then table.insert(parts, string.format("%d not sold: %s", #c.failed, S.Reasons(c.failed))) end
  if c.unsent > 0 then table.insert(parts, string.format("%d not sent", c.unsent)) end
  if why then table.insert(parts, "stopped: " .. why) end
  B.Print(table.concat(parts, "; "))
  B.Events:Fire("SELL_DONE", run, why)
  return c.sold
end

local function settle(run, now)
  local changed = false
  for _, e in ipairs(run.items) do
    if e.state == "sent" then
      local cur = S.Read(e.it.bag, e.it.slot)
      if not cur or not S.Same(e.it, cur) then
        e.state = "sold"
        run.moved = now
        changed = true
      elseif not cur.locked and now - e.at >= S.SETTLE then
        if e.tries < S.TRIES and not run.noRetry and not run.stopping then
          e.state = "wait"
        else
          e.state = "failed"
          e.why = run.noRetry and "the game asked you to confirm (still tradeable to your group)"
            or "the vendor would not take it"
        end
        changed = true
      elseif now - e.at >= S.TIMEOUT then
        e.state = "failed"
        e.why = "no answer"
        run.stopping = run.stopping or "the vendor stopped answering"
        changed = true
      end
    end
  end
  return changed
end

local function send(run, now)
  local any = false
  local out = S.Counts(run).out
  for _, e in ipairs(run.items) do
    if out >= pace() or S.run ~= run or run.stopping then break end
    if e.state == "wait" then
      if not S.VendorOpen() then
        run.stopping = "the vendor's window closed"
        break
      end
      local cur = S.Read(e.it.bag, e.it.slot)
      if not cur or not S.Same(e.it, cur) then
        e.state = "gone"
      elseif cur.locked then
        e.state = "failed"
        e.why = "locked"
      else
        e.state = "sent"
        e.at = now
        e.tries = e.tries + 1
        out = out + 1
        run.moved = now
        any = true
        useItem(e.it.bag, e.it.slot)
      end
    end
  end
  return any
end

-- One look at the bags: sales done or turned down, the next sales made,
-- the run over. Run on every bag event and on the timer.
function S.Step()
  local run = S.run
  if not run or S.busy then return end
  S.busy = true
  local ok, err = pcall(function()
    local now = B.Now()
    local changed = settle(run, now)
    if not run.stopping and not S.VendorOpen() then run.stopping = "the vendor's window closed" end
    if not run.stopping then
      if send(run, now) then changed = true end
    end
    if run.stopping then
      for _, e in ipairs(run.items) do
        if e.state == "wait" then e.state = "unsent" end
      end
    end
    local c = S.Counts(run)
    if c.out == 0 and c.wait == 0 then return S.Finish(run.stopping) end
    if changed and S.run == run then B.Events:Fire("SELL_PROGRESS", run) end
  end)
  S.busy = false
  if not ok then
    if S.run == run then S.Finish("an error: " .. tostring(err)) end
    B.Print("selling stopped on an error: " .. tostring(err))
  end
end

-- Sells the items of a pick that are to be sold. Returns true, or false
-- and why not.
function S.Start(sel)
  if S.run then return false, "still selling" end
  if V.job then return false, "still buying " .. V.job.name end
  if not S.VendorOpen() then return false, "talk to a vendor first" end
  local items = {}
  for _, it in ipairs(sel.sell) do table.insert(items, { it = it, state = "wait", tries = 0 }) end
  if #items == 0 then return false, "nothing to sell" end
  local now = B.Now()
  S.run = { items = items, sel = sel, began = now, moved = now, money0 = money() }
  S.ticker = C_Timer.NewTicker(S.TICK, S.Step)
  S.Step()
  return true
end

-- Ends the run once the sales on their way are answered.
function S.Stop(why)
  local run = S.run
  if not run then return end
  run.stopping = run.stopping or why or "you stopped it"
  S.Step()
end

local function nudge()
  if S.run then S.Step() end
end
B.RegisterEvent("BAG_UPDATE", nudge, true)
B.RegisterEvent("BAG_UPDATE_DELAYED", nudge, true)
B.RegisterEvent("ITEM_LOCK_CHANGED", nudge, true)

B.RegisterEvent("MERCHANT_CLOSED", function()
  if S.run then S.Stop("the vendor's window closed") end
end)

-- Loot from a group can still be traded for a while, and selling it asks
-- first. That question is the player's: VendorBro neither answers it nor
-- sends the item again, so the box stays up for them alone.
B.RegisterEvent("MERCHANT_CONFIRM_TRADE_TIMER_REMOVAL", function()
  if S.run then S.run.noRetry = true end
end, true)
