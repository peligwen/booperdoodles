-- Vendor.lua: buying any number of an item from a vendor in one go.
--
-- A vendor sells one purchase a right-click, and Blizzard's split box
-- on a shift-click stops at what one purchase may hold: 20 coal, so
-- 300 coal is fifteen trips through it. VendorBro makes those purchases
-- itself, and keeps a few on their way at once (the pace, /vb pace,
-- five to start): the next goes out the moment the bags show one has
-- landed, on the bag's own event rather than the next look of a timer.
-- At pace 1 each waits for the last, as Auction Hound's box did.
--
-- The count bought is read from the bags, never assumed, and no more is
-- ever asked of the vendor than the count wanted, so going faster can
-- stop short but never buy too many. A run stops on the game's own
-- error (bags full, out of gold), when the vendor's window closes, or
-- when what is on its way has gone unanswered for a few seconds; a stop
-- leaves no more than the pace's worth on the way, and those that land
-- are counted.
--
-- Only items priced in gold are bought; anything that costs a currency
-- or another item is left to the vendor's own window. An item sold in
-- bundles (arrows by the 200, say) is bought a bundle a purchase, the
-- way a right-click buys it, and a count is rounded up to whole
-- bundles. An item the vendor has only a few of goes one purchase at a
-- time, its stock read between them. The box to ask with is UI.lua.
local ADDON, B = ...

local V = { open = false }
B.Vendor = V

V.TICK = 0.05     -- seconds between looks at the bags while buying, besides the bags' events
V.TIMEOUT = 5     -- something on its way this long with nothing landing stops the rest
V.SETTLE = 0.75   -- after the game refuses a purchase, how long to wait for the rest on their way

-- The game's errors that end a run, by the name of the global holding
-- the text, and how VendorBro says it.
V.STOP_ERRORS = {
  { "ERR_INV_FULL", "your bags are full" },
  { "ERR_BAG_FULL", "your bags are full" },
  { "ERR_NOT_ENOUGH_MONEY", "out of gold" },
  { "ERR_ITEM_MAX_COUNT", "you can carry no more of it" },
  { "ERR_VENDOR_SOLD_OUT", "the vendor has no more" },
}

local function itemCount(itemID)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(itemID) or 0 end
  if type(GetItemCount) == "function" then return GetItemCount(itemID) or 0 end
  return 0
end

local function money()
  return type(GetMoney) == "function" and GetMoney() or 0
end

local function itemIDAt(index)
  if type(GetMerchantItemID) == "function" then
    local id = GetMerchantItemID(index)
    if id then return id end
  end
  local link = type(GetMerchantItemLink) == "function" and GetMerchantItemLink(index)
  return link and tonumber(string.match(link, "item:(%d+)")) or nil
end

------------------------------------------------------------------------
-- The vendor's items, read. Nil where there is none.
--
--   index, itemID, name
--   price      copper a purchase
--   bundle     units a purchase: 1, or 200 for arrows sold by the 200
--   stock      purchases the vendor has left; nil when it never runs out
--   max        the most units one purchase may hold, as the split box has
--   gold       false when it costs anything but gold
--   buyable    false when the game says you cannot buy it
------------------------------------------------------------------------
function V.Info(index)
  if not index then return nil end
  local name, price, bundle, avail, purchasable, extended
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local i = C_MerchantFrame.GetItemInfo(index)
    if type(i) == "table" then
      name, price, bundle, avail = i.name, i.price, i.stackCount, i.numAvailable
      purchasable, extended = i.isPurchasable, i.hasExtendedCost
    end
  end
  if name == nil and type(GetMerchantItemInfo) == "function" then
    local _
    name, _, price, bundle, avail, purchasable, _, extended = GetMerchantItemInfo(index)
  end
  local itemID = itemIDAt(index)
  if not name or not itemID then return nil end
  bundle = math.max(1, bundle or 1)
  local max = type(GetMerchantItemMaxStack) == "function" and GetMerchantItemMaxStack(index) or 1
  return {
    index = index, itemID = itemID, name = name,
    price = price or 0, bundle = bundle,
    stock = (avail and avail >= 0) and avail or nil,
    max = math.max(1, max or 1),
    gold = not extended,
    buyable = purchasable ~= false,
  }
end

-- A merchant can offer the same item on several different terms.
function V.CheckOffer(offer)
  if not offer then return nil, "the vendor has nothing there" end
  if not V.IsOpen() then return nil, "the vendor's window closed" end
  local info = V.Info(offer.index)
  if not info or info.itemID ~= offer.itemID or not info.gold or not info.buyable
      or info.price ~= offer.price or info.bundle ~= offer.bundle then
    return nil, "the vendor offer changed or is unavailable; select the item again"
  end
  return info
end

function V.Count()
  return type(GetMerchantNumItems) == "function" and GetMerchantNumItems() or 0
end

-- The vendor's index for an item, and the item read; nil when the
-- vendor does not sell it.
function V.Find(itemID)
  if not itemID then return nil end
  for i = 1, V.Count() do
    if itemIDAt(i) == itemID then return i, V.Info(i) end
  end
  return nil
end

-- The vendor's items whose name holds text, any case. A name that is
-- the text exactly is the only match.
function V.FindByName(text)
  local want = string.lower(text or "")
  if want == "" then return {} end
  local out = {}
  for i = 1, V.Count() do
    local info = V.Info(i)
    if info then
      local name = string.lower(info.name)
      if name == want then return { info } end
      if string.find(name, want, 1, true) then table.insert(out, info) end
    end
  end
  return out
end

-- Units one call buys: a bundle for an item sold in bundles, as a
-- right-click does, else as many as one purchase may hold.
function V.PerCall(info)
  if info.bundle > 1 then return info.bundle end
  return info.max
end

-- Purchases kept on their way at once: the pace, or one for an item
-- the vendor has only a few of, whose stock is read between purchases.
function V.Pace(info)
  if info and info.stock then return 1 end
  local n = math.floor(tonumber(B.Settings().pace) or 1)
  return math.max(1, math.min(B.PACE_MAX, n))
end

------------------------------------------------------------------------
-- Room in the bags for more of an item: the empty slots of every bag
-- that takes it, a stack's worth each, and what its own stacks there
-- still hold. The reagent bag takes crafting reagents only, and a
-- profession bag only its own kind. An estimate: the game decides.
------------------------------------------------------------------------
local function takes(bag, itemID)
  local reagentBag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if reagentBag and bag == reagentBag then
    local reagent = C_Item and C_Item.GetItemInfo and select(17, C_Item.GetItemInfo(itemID))
    return reagent and true or false
  end
  if C_Container and C_Container.GetContainerNumFreeSlots then
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    if family and family ~= 0 then
      local mine = C_Item and C_Item.GetItemFamily and C_Item.GetItemFamily(itemID)
      return bit and bit.band and mine and bit.band(mine, family) ~= 0 or false
    end
  end
  return true
end

function V.Room(itemID)
  if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then return nil end
  local stack = B.MaxStack(itemID) or 1
  local room = 0
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    local n = C_Container.GetContainerNumSlots(bag) or 0
    if n > 0 and takes(bag, itemID) then
      for slot = 1, n do
        local s = C_Container.GetContainerItemInfo(bag, slot)
        if not s then
          room = room + stack
        elseif s.itemID == itemID then
          room = room + math.max(0, stack - (s.stackCount or 0))
        end
      end
    end
  end
  return room
end

------------------------------------------------------------------------
-- What a count comes to.
--
--   units    the count rounded up to whole bundles
--   cost     copper for them
--   afford   the most units the gold buys; nil for a free item
--   stock    the most units the vendor has; nil when it never runs out
--   room     about how many more the bags hold
--   most     the least of those three: what Max asks for
--   why      what stops the count outright, the gold or the stock
--   warn     the bags, which may be wrong: the purchase is tried anyway
------------------------------------------------------------------------
function V.Plan(info, qty)
  qty = math.max(0, math.floor(tonumber(qty) or 0))
  local purchases = math.ceil(qty / info.bundle)
  local p = { units = purchases * info.bundle, cost = purchases * info.price }
  if info.price > 0 then p.afford = math.floor(money() / info.price) * info.bundle end
  if info.stock then p.stock = info.stock * info.bundle end
  p.room = V.Room(info.itemID)
  for _, cap in pairs({ a = p.afford, s = p.stock, r = p.room }) do
    if not p.most or cap < p.most then p.most = cap end
  end
  if p.most then p.most = math.floor(p.most / info.bundle) * info.bundle end
  if p.afford and p.units > p.afford then
    p.why = string.format("you can afford %d", p.afford)
  elseif p.stock and p.units > p.stock then
    p.why = string.format("the vendor has %d", p.stock)
  elseif p.room and p.units > p.room then
    p.warn = string.format("your bags hold about %d more", p.room)
  end
  return p
end

-- The count the box starts at: the last count bought of the item, else
-- one full stack of it.
function V.DefaultQty(info)
  local last = B.db and B.db.lastQty and B.db.lastQty[info.itemID]
  if last and last > 0 then return last end
  local stack = B.MaxStack(info.itemID) or 1
  return math.ceil(stack / info.bundle) * info.bundle
end

function V.Remember(itemID, qty)
  if not B.db or not itemID or not qty or qty <= 0 then return end
  B.db.lastQty = B.db.lastQty or {}
  B.db.lastQty[itemID] = qty
end

------------------------------------------------------------------------
-- The run.
--
--   V.job    itemID, name, price, bundle; want, the units asked for;
--            start, the count in the bags before; sent, units asked of
--            the vendor so far; got, units arrived; calls, purchases
--            made; began, when; moved, when last a purchase went out
--            or landed; stopping, why it is to end; refused, once the
--            game has turned one down
--
-- What is on its way is sent - got. The next purchase goes out while
-- that is under the pace's worth of purchases, so the vendor always
-- has a few to answer.
------------------------------------------------------------------------
local function progress()
  B.Events:Fire("VENDOR_PROGRESS", V.job)
end

-- Ends the run and says in chat what it bought. Returns the units.
function V.Finish(why)
  local job = V.job
  V.job = nil
  if V.ticker then
    V.ticker:Cancel()
    V.ticker = nil
  end
  if not job then return 0 end
  local got = math.max(0, itemCount(job.itemID) - job.start)
  local cost = B.Money(math.floor(got / job.bundle) * job.price)
  local secs = string.format("%.1fs", math.max(0, B.Now() - job.began))
  if why then
    B.Printf("bought %d of %d x %s for %s in %s; stopped: %s", got, job.want, job.name, cost, secs, why)
  else
    B.Printf("bought %d x %s for %s in %s", got, job.name, cost, secs)
  end
  B.Events:Fire("VENDOR_DONE", job, why)
  return got
end

-- Sends what the pace allows; stops sending as soon as the run is
-- over or told to stop, which an error the purchase raised at once
-- can do in the middle of this.
local function send(job, now)
  local index = job.offer.index
  local any = false
  while V.job == job and not job.stopping and job.sent < job.want do
    local out = job.sent - job.got
    local info, why = V.CheckOffer(job.offer)
    if not info then
      if out <= 0 then V.Finish(why) else job.stopping = why end
      break
    end
    local per = V.PerCall(info)
    if out >= V.Pace(info) * per then break end
    local n = math.min(per, job.want - job.sent)
    if info.stock then
      if info.stock <= 0 then
        if out <= 0 then V.Finish("the vendor has no more") end
        break
      end
      n = math.min(n, info.stock * info.bundle)
    end
    -- gold for what is on its way is not gone from the purse until it
    -- lands, so it is set aside here; short of it, the purse is read
    -- again once the rest have landed
    if info.price > 0 then
      local owed = math.ceil(out / info.bundle) * info.price
      if money() - owed < math.ceil(n / info.bundle) * info.price then
        if out <= 0 then V.Finish("out of gold") end
        break
      end
    end
    job.sent = job.sent + n
    job.calls = job.calls + 1
    job.moved = now
    any = true
    if info.bundle > 1 then
      BuyMerchantItem(index)
    else
      BuyMerchantItem(index, n)
    end
  end
  return any
end

-- One look at the bags: purchases landed, the run done, or the next
-- purchases made. Run on every bag event and on the timer.
function V.Step()
  local job = V.job
  if not job or V.busy then return end
  V.busy = true
  local ok, err = pcall(function()
    local now = B.Now()
    local got = itemCount(job.itemID) - job.start
    local landed = got > job.got
    job.got = got
    if landed then job.moved = now end
    if job.got >= job.want then return V.Finish() end
    local out = job.sent - job.got
    if job.stopping then
      if out <= 0 then return V.Finish(job.stopping) end
      local wait = job.refused and V.SETTLE or V.TIMEOUT
      if now - job.moved >= wait then return V.Finish(job.stopping) end
      if landed then progress() end
      return
    end
    if out > 0 and now - job.moved >= V.TIMEOUT then
      return V.Finish("the vendor stopped answering")
    end
    local sent = send(job, now)
    if V.job == job and (landed or sent) then progress() end
  end)
  V.busy = false
  if not ok then
    if V.job == job then V.Finish("an error: " .. tostring(err)) end
    B.Print("the run stopped on an error: " .. tostring(err))
  end
end

-- Starts buying qty units of the item at the vendor's index. Returns
-- true, or false and why not.
function V.Start(index, qty, offer)
  if V.job then return false, "still buying " .. V.job.name end
  if B.Sell and B.Sell.run then return false, "still selling; wait for it or /vb stop" end
  local info, reason = V.CheckOffer(offer or V.Info(index))
  if not info then return false, reason end
  local p = V.Plan(info, qty)
  if p.units <= 0 then return false, "nothing to buy" end
  if p.why then return false, p.why end
  V.Remember(info.itemID, math.floor(tonumber(qty) or 0))
  local now = B.Now()
  V.job = {
    offer = info,
    itemID = info.itemID, name = info.name, price = info.price, bundle = info.bundle,
    want = p.units, start = itemCount(info.itemID), sent = 0, got = 0, calls = 0,
    began = now, moved = now,
  }
  V.ticker = C_Timer.NewTicker(V.TICK, V.Step)
  V.Step()
  return true
end

-- Ends the run once the purchases on their way have landed.
function V.Stop(why)
  local job = V.job
  if not job then return end
  job.stopping = job.stopping or why or "you stopped it"
  V.Step()
end

function V.IsOpen()
  if V.open then return true end
  return type(MerchantFrame) == "table" and MerchantFrame.IsShown and MerchantFrame:IsShown() and true or false
end

B.RegisterEvent("MERCHANT_SHOW", function() V.open = true end)

B.RegisterEvent("MERCHANT_CLOSED", function()
  V.open = false
  V.Stop("the vendor's window closed")
end)

-- A purchase landing: the bags change, and the next goes out at once.
local function nudge()
  if V.job then V.Step() end
end
B.RegisterEvent("BAG_UPDATE", nudge, true)
B.RegisterEvent("BAG_UPDATE_DELAYED", nudge, true)
B.RegisterEvent("MERCHANT_UPDATE", nudge, true)

-- The game's error for a purchase it refused: that purchase never
-- lands, so it is taken off what is on its way, and the run ends once
-- the rest have landed or been refused too. The text comes second on
-- this client, first on older ones.
B.RegisterEvent("UI_ERROR_MESSAGE", function(...)
  local job = V.job
  if not job or job.sent <= job.got then return end
  for i = 1, select("#", ...) do
    local msg = select(i, ...)
    if type(msg) == "string" then
      for _, e in ipairs(V.STOP_ERRORS) do
        if _G[e[1]] and msg == _G[e[1]] then
          if not job.refused then
            job.refused = true
            job.stopping = e[2]
          end
          local per = V.PerCall(job.offer)
          job.sent = job.sent - math.min(per, job.sent - job.got)
          job.moved = B.Now()
          V.Step()
          return
        end
      end
    end
  end
end)
